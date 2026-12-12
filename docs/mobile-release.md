# Hlang mobile release configuration

## Production endpoints

The Flutter application targets the deployed Go API by default:

- API: `https://hlang.onrender.com`
- Supabase Auth project: `https://yeocimdvrjseybsfxlll.supabase.co`

The mobile app must use the Supabase **publishable** API key. Never use a Supabase secret key or legacy service-role key in a mobile build.

## GitHub Actions

Add the following repository Actions secret:

- Name: `HLANG_SUPABASE_PUBLISHABLE_KEY`
- Value: the active `sb_publishable_...` key from the Hlang Supabase project.

Path in GitHub: repository **Settings → Secrets and variables → Actions → New repository secret**.

The Flutter workflow passes this secret as a Dart define to Android and iOS builds. The secret is not printed in build logs. Without it, the APK can compile but Supabase sign-in will display a configuration error.

## Local Android build

From `apps/mobile`:

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release \
  --dart-define=HLANG_API_BASE_URL=https://hlang.onrender.com \
  --dart-define=HLANG_SUPABASE_URL=https://yeocimdvrjseybsfxlll.supabase.co \
  --dart-define=HLANG_SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

Do not commit the real key or place it in screenshots, issue comments, or source files.

## Release status

The CI workflow currently produces an Android debug APK for device validation. A production release still requires a private Android signing keystore and its passwords stored as GitHub Actions secrets, plus a signed release build. Do not distribute a debug-signed APK as the final public release.
