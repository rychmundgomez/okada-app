# Push notifications setup

Push is optional: until these steps are done the app works normally, just without notifications.

## 1. Firebase project
1. https://console.firebase.google.com > Add project (name: okada).
2. Add an **Android app** with package name `com.okada.okada_app`.
3. Download `google-services.json` and save it as `android/app/google-services.json`.
   (Do not commit it: it is already in `.gitignore`.)

## 2. Android Gradle files (not tracked in Git)
`android/settings.gradle.kts`, inside the `plugins { ... }` block add:
```kotlin
id("com.google.gms.google-services") version "4.4.2" apply false
```
`android/app/build.gradle.kts`, inside the `plugins { ... }` block add:
```kotlin
id("com.google.gms.google-services")
```

## 3. Database
Run `supabase/migrations/20261201010000_device_tokens.sql` in the Supabase SQL editor.

## 4. Firebase service account (lets the server send)
Firebase console > Project settings > Service accounts > **Generate new private key**.
Keep that JSON file private. Never commit it.

## 5. Secrets
Supabase dashboard > Edge Functions > Secrets, add:
- `FIREBASE_SERVICE_ACCOUNT` = the full contents of the JSON file
- `WEBHOOK_SECRET` = any long random string (you choose it)

## 6. Deploy the function
```
npx supabase login
npx supabase link --project-ref <your project ref>
npx supabase functions deploy notify --no-verify-jwt
```

## 7. Two database webhooks
Supabase dashboard > Integrations > Database Webhooks > Create:

| Name | Table | Events | Type |
|---|---|---|---|
| notify_offers | `ride_offers` | Insert | Supabase Edge Function: `notify` |
| notify_rides | `rides` | Update | Supabase Edge Function: `notify` |

On both, add the HTTP header `x-webhook-secret` with the same value as `WEBHOOK_SECRET`.

## 8. Test
Run `flutter pub get`, then run the app (allow notifications when asked). Request a ride from one phone
with the second phone's rider online and the app in the background: the rider phone should get "New ride request".
Check function errors at Edge Functions > notify > Logs.
