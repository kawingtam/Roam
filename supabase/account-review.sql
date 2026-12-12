-- Owner-only account management, separate from the Roam app UI.
begin;
create table if not exists roam_private.account_review_audit (
 id bigint generated always as identity primary key,
 actor uuid not null, target uuid not null,
 action text not null check(action in ('rename','delete')),
 details jsonb not null, created_at timestamptz not null default now()
);
alter table roam_private.account_review_audit enable row level security;
revoke all on roam_private.account_review_audit from public,anon,authenticated;
create or replace function roam_private.manage_registration_accounts(payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare transfer record; recipient uuid;
 uid uuid:=auth.uid(); action text:=payload->>'action'; target uuid;
 account public.roam_registration_requests%rowtype; next_name text; accounts jsonb;
begin
 if uid is null or not exists(select 1 from public.roam_registration_admins a join auth.users u on u.id=a.user_id where a.user_id=uid and lower(u.email)='kawingtam7@gmail.com' and u.email_confirmed_at is not null) then
  raise exception 'Only the registration owner can manage accounts' using errcode='42501';
 end if;
 if action in ('rename','delete') then
  target:=(payload->>'user_id')::uuid;
  -- Lock Auth first: new Roam foreign-key references cannot race account deletion.
  perform 1 from auth.users where id=target for update;
  if not found then raise exception 'Account not found'; end if;
  select * into account from public.roam_registration_requests where user_id=target for update;
  if not found then raise exception 'Account not found'; end if;
  if action='rename' then
   next_name:=btrim(payload->>'name');
   if next_name is null or length(next_name) not between 1 and 100 then raise exception 'Name must contain 1 to 100 characters'; end if;
   update auth.users set raw_user_meta_data=coalesce(raw_user_meta_data,'{}'::jsonb)||jsonb_build_object('name',next_name) where id=target;
   update public.roam_registration_requests set name=next_name where user_id=target;
   insert into roam_private.account_review_audit(actor,target,action,details) values(uid,target,'rename',jsonb_build_object('previous_name',account.name,'name',next_name));
  else
   if target=uid or exists(select 1 from public.roam_registration_admins where user_id=target) then raise exception 'Administrator accounts cannot be deleted'; end if;
   if coalesce(lower(btrim(payload->>'confirm_email')),'')<>account.email then raise exception 'Type the exact account email to confirm deletion'; end if;
   for transfer in
    select id as trip from public.roam_trips where owner=target
    union select trip from public.roam_expenses where "user"=target
    union select trip from public.roam_categories where creator=target
    order by trip
   loop
    recipient:=(payload->'recipients'->>transfer.trip)::uuid;
    perform 1 from public.roam_members m
     join public.roam_registration_requests r on r.user_id=m."user"
     where m.trip=transfer.trip and m."user"=recipient and recipient<>target
       and r.status='approved' for share of m,r;
    if not found then raise exception 'Select an approved remaining member for every affected trip'; end if;
    update public.roam_expenses set "user"=recipient
     where trip=transfer.trip and "user"=target;
    update public.roam_categories set creator=recipient
     where trip=transfer.trip and creator=target;
    update public.roam_trips set owner=recipient
     where id=transfer.trip and owner=target;
   end loop;
   delete from public.roam_members where "user"=target;
   insert into roam_private.account_review_audit(actor,target,action,details)
    values(uid,target,'delete',jsonb_build_object('email',account.email,'name',account.name,
      'previous_status',account.status,'recipients',coalesce(payload->'recipients','{}'::jsonb)));
   delete from auth.users where id=target;
  end if;
 elsif action is distinct from 'list' then raise exception 'Unknown account action';
 end if;
 select coalesce(jsonb_agg(to_jsonb(q) order by (q.status='pending') desc,q.created_at desc),'[]'::jsonb) into accounts from (
  select r.user_id,r.email,r.name,r.status,u.created_at,(u.email_confirmed_at is not null) as email_confirmed,
   exists(select 1 from public.roam_registration_admins a where a.user_id=r.user_id) as administrator,
   coalesce((
    select jsonb_agg(jsonb_build_object('id',t.id,'name',t.name,'members',coalesce((
     select jsonb_agg(jsonb_build_object('id',other.user_id,'name',other.name,'email',other.email) order by other.name,other.email)
     from public.roam_members m join public.roam_registration_requests other on other.user_id=m."user"
     where m.trip=t.id and m."user"<>r.user_id and other.status='approved'
    ),'[]'::jsonb)) order by t.name,t.id)
    from public.roam_trips t where t.owner=r.user_id
      or exists(select 1 from public.roam_expenses e where e.trip=t.id and e."user"=r.user_id)
      or exists(select 1 from public.roam_categories c where c.trip=t.id and c.creator=r.user_id)
   ),'[]'::jsonb) as transfer_trips,
   (select count(*) from public.roam_trips t where t.owner=r.user_id) as trips,
   (select count(*) from public.roam_expenses e where e."user"=r.user_id) as expenses,
   (exists(select 1 from public.roam_trips t where t.owner=r.user_id)
    or exists(select 1 from public.roam_expenses e where e."user"=r.user_id)
    or exists(select 1 from public.roam_categories c where c.creator=r.user_id)
    or exists(select 1 from public.roam_members m where m."user"=r.user_id)
    or exists(select 1 from storage.objects o where o.owner=r.user_id or o.owner_id=r.user_id::text)) as has_data
  from public.roam_registration_requests r join auth.users u on u.id=r.user_id
  order by (r.status='pending') desc,r.created_at desc limit 200
 ) q;
 return jsonb_build_object('accounts',accounts,'total',(select count(*) from public.roam_registration_requests));
end$$;
revoke all on function roam_private.manage_registration_accounts(jsonb) from public,anon;
grant execute on function roam_private.manage_registration_accounts(jsonb) to authenticated;
create or replace function public.roam_manage_registration_accounts(payload jsonb) returns jsonb
language sql security invoker set search_path='' as $$select roam_private.manage_registration_accounts(payload)$$;
revoke all on function public.roam_manage_registration_accounts(jsonb) from public,anon;
grant execute on function public.roam_manage_registration_accounts(jsonb) to authenticated;
-- Keep existing receipt paths readable by current members after ownership changes.
create or replace function roam_private.receipt_allowed(path text,writing boolean) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
  select 1 from public.roam_expenses e
  where e.deleted=0 and roam_private.member_of(e.trip)
    and (case when writing then e."user"=auth.uid() and path=e."user"::text||'/'||e.id
              else path=e."user"::text||'/'||e.id or path=e.receipt end)
 );
$$;
commit;
