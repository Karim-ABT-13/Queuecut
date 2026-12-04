# Background push notifications — not enabled in this release

The current frontend supports Supabase Realtime updates and browser notifications while QueueCut is open. It does **not** send background push notifications after the browser is closed.

To enable true Web Push later:

1. Add a `push_subscriptions` table with owner-only RLS and store each browser's PushSubscription JSON.
2. Add a subscribe/unsubscribe flow that calls `Notification.requestPermission()` and `registration.pushManager.subscribe()` over HTTPS.
3. Deploy a server-side sender (Supabase Edge Function) that is invoked only by a trusted database webhook or authenticated server event.
4. Store VAPID private key and subject as Supabase Function secrets. Never expose them in `config.js`, frontend JavaScript, GitHub, or browser storage.
5. Verify webhook signatures/caller authorization, rate-limit sends, handle expired subscriptions (410), and never send customer phone/name data in push payloads.
6. Test on supported Android browsers and account for iOS/PWA platform requirements.

Do not describe background push as available until this infrastructure has been deployed and tested on real devices.
