create table roam_private.decision_email_jobs (
 token_hash bytea primary key,
 user_id uuid not null references public.roam_registration_requests(user_id) on delete cascade,
 decision text not null check (decision in ('approved','rejected')),
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 delivery text not null default 'queued' check (delivery in ('queued','sending','sent','failed'))
);
alter table roam_private.decision_email_jobs enable row level security;
revoke all on roam_private.decision_email_jobs from public, anon, authenticated;
create index decision_email_jobs_user_created on roam_private.decision_email_jobs(user_id,created_at desc);

create function roam_private.queue_decision_email(account public.roam_registration_requests) returns boolean
language plpgsql security definer set search_path='' as $$
declare sender_url text; token text;
begin
 select decrypted_secret into sender_url from vault.decrypted_secrets where name='roam_decision_email_url';
 if sender_url is null then return false; end if;
 token := replace(gen_random_uuid()::text || gen_random_uuid()::text,'-','');
 insert into roam_private.decision_email_jobs(token_hash,user_id,decision,reviewed_at)
 values(sha256(convert_to(token,'UTF8')),account.user_id,account.status,account.reviewed_at);
 perform net.http_post(url:=sender_url,body:=jsonb_build_object('token',token),timeout_milliseconds:=30000);
 return true;
end $$;
revoke all on function roam_private.queue_decision_email(public.roam_registration_requests) from public,anon,authenticated;

create function roam_private.notify_decision_email() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform roam_private.queue_decision_email(new);
 return new;
end $$;
revoke all on function roam_private.notify_decision_email() from public,anon,authenticated;
create trigger roam_send_decision_email after update of status on public.roam_registration_requests
for each row when (old.status is distinct from new.status and new.status in ('approved','rejected') and new.reviewed_by is not null)
execute function roam_private.notify_decision_email();

create function public.roam_claim_decision_email(job_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if job_token is null or job_token !~ '^[0-9a-f]{64}$' then return null; end if;
 update roam_private.decision_email_jobs j set delivery='sending'
 from public.roam_registration_requests r
 where j.token_hash=sha256(convert_to(job_token,'UTF8'))
   and j.delivery='queued' and j.created_at>now()-interval '10 minutes'
   and r.user_id=j.user_id and r.status=j.decision and r.reviewed_at is not distinct from j.reviewed_at
 returning jsonb_build_object('email',r.email,'name',r.name,'status',r.status) into result;
 return result;
end $$;
revoke all on function public.roam_claim_decision_email(text) from public,authenticated;
grant execute on function public.roam_claim_decision_email(text) to anon;

create function public.roam_finish_decision_email(job_token text,sent boolean) returns void
language sql security definer set search_path='' as $$
 update roam_private.decision_email_jobs set delivery=case when sent then 'sent' else 'failed' end
 where job_token ~ '^[0-9a-f]{64}$' and token_hash=sha256(convert_to(job_token,'UTF8')) and delivery='sending';
$$;
revoke all on function public.roam_finish_decision_email(text,boolean) from public,authenticated;
grant execute on function public.roam_finish_decision_email(text,boolean) to anon;

create function public.roam_resend_decision_email(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare account public.roam_registration_requests%rowtype;
begin
 if not exists(select 1 from public.roam_registration_admins a join auth.users u on u.id=a.user_id
  where a.user_id=auth.uid() and lower(u.email)='kawingtam7@gmail.com' and u.email_confirmed_at is not null)
 then raise exception 'Only the registration owner can resend decision emails' using errcode='42501'; end if;
 select * into account from public.roam_registration_requests where user_id=target for update;
 if not found or account.status not in ('approved','rejected') then raise exception 'Save a decision before sending an email'; end if;
 if exists(select 1 from roam_private.decision_email_jobs where user_id=target and created_at>now()-interval '30 seconds')
 then raise exception 'An email was just queued. Wait 30 seconds before resending'; end if;
 if not roam_private.queue_decision_email(account) then raise exception 'The Gmail sender is still being connected'; end if;
end $$;
revoke all on function public.roam_resend_decision_email(uuid) from public,anon;
grant execute on function public.roam_resend_decision_email(uuid) to authenticated;