<div align="center">

# 🌿 Roam

**Little receipts. Lovely adventures.**

A cozy travel expense tracker for coffee stops, train tickets, and everything you split along the way.

[🌷 Try the sample trip](https://kawingtam.github.io/Roam/preview/) · [🧳 Open Roam](https://kawingtam.github.io/Roam/)

</div>

## 🧳 Pack your trip

1. **Make a little home for your trip.** Choose a name and currency, then invite your travel companions.
2. **Save the little things.** Pick a category, enter the amount, and add a receipt photo or note if you like.
3. **See where it all went.** Check your trip total, browse spending by category, or switch between currency views.

Going through a tunnel? Save the expense on your device and sync when you’re back online. 🌦️

| In Roam | What you’ll find |
| --- | --- |
| 🏡 **Home** | Your current trip, spending chart, and biggest categories |
| ➕ **Add** | A few small steps to save an expense |
| 🌿 **More** | Trips, invitations, categories, and sync |

## 💌 Bring a travel buddy

Create an account, confirm your email, and wait for the Roam admin’s decision. Roam emails you when your registration is approved or denied.

New trip invitations open in **Roam 1.3.5 or later** on Android when supported links are enabled. Everyone else can open the same invitation on the web. The Android app is distributed privately.

The [sample trip](https://kawingtam.github.io/Roam/preview/) is open to explore without an account and uses sample data.

## 🔐 A little privacy

Trip members can see shared expenses and receipts. Each traveler can edit or delete the expenses they own. If an admin removes an account, they can transfer its transactions to a remaining member of each affected trip so the trip totals are preserved.

GitHub hosts the web app and source. Supabase stores accounts, trip records, and private receipts. Offline entries stay on your device until they sync, so check for **Synced** before clearing browser storage or switching devices.

## 🛠️ Behind the scenes

- **React, TypeScript, and Vite** for the web app, with **Capacitor** for Android
- **Supabase Auth, Postgres, and Storage** for access, trip records, and receipts
- **IndexedDB and a service worker** for offline records and the web app
- **Frankfurter** for daily reference exchange rates. Original amounts stay in the currency entered.

```bash
git clone https://github.com/kawingtam/Roam.git
cd Roam
npm install
npm run dev:pages
```

See the [development guide](DEVELOPMENT.md) and [backend setup](supabase/SETUP.md) for local configuration and deployment.

<div align="center">

🌿 **See you on the next trip.**

</div>
