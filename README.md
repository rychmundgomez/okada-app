# okada-app
A proposed motorcycle ride-hailing platform for the Volta Region, Ghana.

Stack: Flutter (Android first) + Supabase (Postgres/PostGIS, phone auth, realtime, storage).

## Setup
1. Add your Google Maps key to `android/local.properties` (git-ignored): `MAPS_API_KEY=<key>`
2. `flutter pub get`
3. In Supabase, run these in the SQL editor, in order:
   `supabase/migrations/20261021200000_init_schema.sql`, then `supabase/migrations/20261201000000_ride_flow.sql`, then `supabase/migrations/20261201010000_device_tokens.sql`.
   Push notifications are optional: see `docs/PUSH_NOTIFICATIONS.md`.
4. Supabase > Authentication > Providers > Phone: connect an SMS provider (or add a test number).
5. Run:
   `flutter run --dart-define=SUPABASE_URL=<url> --dart-define=SUPABASE_ANON_KEY=<anon key>`

First admin: `update public.profiles set role = 'admin' where phone = '233XXXXXXXXX';`

## GitHub build
Every push to `main` builds the APK and AAB and publishes them to the **Latest build** release.
Repo secrets (Settings > Secrets and variables > Actions):
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`: needed for sign-in. Nothing is published without them.
- `MAPS_API_KEY`: needed for the map to show.
- `RELEASE_KEYSTORE_BASE64`, `RELEASE_KEYSTORE_PASSWORD`, `RELEASE_KEY_ALIAS`, `RELEASE_KEY_PASSWORD`: only for Play Store. Without them the test key is used.
