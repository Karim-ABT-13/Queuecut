# QueueCut SaaS

QueueCut is a bilingual (Arabic/French) queue-management PWA for barbershops. This package contains the frontend, Supabase database migrations, a smoke-test script, and a pilot-launch checklist.

## Important release status

This is a **pilot candidate**, not a fully deployed commercial service yet. The hardening migration and frontend changes must be applied to your own Supabase project and tested with separate customer, shop-owner, and admin accounts. No live payment gateway or background Web Push provider is configured in this package.

## 1. Configure Supabase

1. Create a Supabase project.
2. Open **SQL Editor**.
3. Run `supabase/migrations/001_queuecut.sql` first.
4. Run `supabase/migrations/002_production_hardening.sql` second.
5. Run `supabase/tests/production_smoke_tests.sql` and confirm it completes without an exception.
6. In **Project Settings → API**, copy the Project URL and anon/publishable key into `config.js`.
   - The anon/publishable key is intended for browser use with RLS enabled.
   - Never put the `service_role` key in `config.js`, HTML, JavaScript, GitHub, or any public repository.
7. In **Database → Replication**, verify `tickets` is included in `supabase_realtime`. Migration 002 attempts to add it automatically.
8. In **Authentication → URL Configuration**, set the production Site URL and allowed redirect URLs to your deployed domain.
9. In Authentication settings, enable email confirmation for production and configure SMTP before public launch.

## 2. Create the platform administrator

Create the trusted operator account through Supabase Auth, then copy its Auth user UUID. Run this once in SQL Editor as the project owner:

```sql
update public.profiles
set role = 'admin'
where id = 'REPLACE_WITH_TRUSTED_AUTH_USER_UUID';
```

There is intentionally no public admin registration route. The Admin button appears only for a profile whose role is `admin`. Never expose the service-role key to the browser.

## 3. Deploy

Upload the contents of this folder to a static host such as GitHub Pages or Netlify. Ensure `config.js` contains the correct project URL and public anon/publishable key. Use HTTPS; browser notifications require a secure context.

## 4. Included SaaS controls

- Profile reads restricted to the signed-in user's own profile; profile role cannot be changed through the client.
- Public directory access is limited to active shop/service fields.
- Customer ticket position is returned through an authenticated RPC rather than exposing other customers' ticket rows.
- Queue admission validates shop opening hours in the shop timezone, active services, duplicate active tickets, and plan ticket limits.
- Service count limits are checked by a database trigger.
- Shop owners can edit shop information, hours, services, and deactivate their shop.
- Paid plan requests are reviewed by an administrator. Approval activates a one-month plan period.
- Admin can review subscription requests and deactivate/reactivate shops.
- Realtime updates can show an in-app message and a browser notification while the app is open and permission has been granted.

## 5. Subscription and payment limitation

The current billing workflow is **manual approval**, not automated payment processing. The barber requests Starter or Pro, the platform admin reviews it, and approval activates the plan for one month. Verify payment separately before approving. Do not advertise automatic recurring billing until a compliant payment provider, signed server-side webhooks, renewal handling, failed-payment handling, and cancellation flow have been integrated.

Plan defaults in `plan_catalog` are examples in DZD and should be confirmed before offering them commercially. Free: 3 active services / 100 tickets per month; Starter: 15 / 1,000; Pro: 100 / unlimited. Database limits are enforced for service creation and queue admission.

## 6. Notifications limitation

This version uses Supabase Realtime plus the browser Notification API. Notifications are only received while the app is running and connected. Background push notifications when the browser is closed require a push subscription flow, VAPID keys stored as Supabase secrets, and a deployed server-side sender; these are not configured here.

## 7. Smoke and pilot testing

Run `supabase/tests/production_smoke_tests.sql` after migrations. Then manually complete the test matrix below using separate accounts:

| Test | Expected result |
|---|---|
| Customer A signs up and joins a shop | One waiting ticket is created |
| Customer A tries to join the same shop again | Server rejects the duplicate active ticket |
| Customer B opens Customer A's ticket ID in the position RPC | RPC rejects access |
| Customer account reads another profile | No row is returned |
| Customer tries to update profile role | Database permission denied |
| Owner creates services up to plan limit | Allowed |
| Owner exceeds service limit | Database rejects insert |
| Shop owner starts two tickets simultaneously | Only one can become serving |
| Customer joins outside shop hours | Server rejects the request |
| Owner edits another shop | RPC rejects the request |
| Non-admin opens admin RPC | RPC rejects the request |
| Admin approves a paid-plan request | Shop plan and expiry are updated |
| Admin deactivates a shop | Shop disappears from public directory |
| Customer's ticket becomes serving | Realtime message/browser notification appears if app is open |

Also test on a real Android phone and a desktop browser, in Arabic RTL and French LTR. Test weak connectivity and reloads. Never use real customer personal data in test accounts.

## 8. First-salon pilot checklist

1. Get the salon owner's permission and agree on a 7-day pilot.
2. Create the owner's account together; owner creates the shop and enters accurate hours, phone, and services.
3. Ask the owner to keep QueueCut open on a dedicated phone/tablet during business hours.
4. Put a QR code/link at the reception so customers can open QueueCut; explain that the first pilot is an operational test.
5. Start with a small group of consenting customers and verify ticket order with the owner.
6. Record issues without collecting unnecessary customer data: failed join, incorrect order, wait estimate, notification, connection loss, and usability feedback.
7. At the end of each day, compare QueueCut's completed count with the owner's manual tally.
8. At day 7, review reliability, time saved, and the owner's willingness to continue before discussing a paid plan.

Do not claim the salon pilot has happened until a real salon has completed it and the results have been reviewed.

## 9. Known launch blockers

- Configure and verify Supabase, SMTP, Auth redirect URLs, and Realtime in the target project.
- Complete the manual security/end-to-end test matrix with at least three separate accounts.
- Add a real payment provider if automatic billing is required.
- Add background push infrastructure if notifications must arrive when the app is closed.
- Review privacy/terms with a qualified local professional and publish a real support/contact channel.
- Set up database backups, monitoring, error reporting, and an incident/contact process.
