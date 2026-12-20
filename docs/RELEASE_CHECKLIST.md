# Talku — iOS & Android Release Checklist

## 1. Supabase Setup
- [ ] Run [schema.sql](file:///C:/Users/micha/Desktop/Flutter/talku/supabase/schema.sql) in **Supabase Dashboard → SQL Editor**.
- [ ] Verify tables exist: `profiles`, `friendships`, `messages`, `calls`.
- [ ] Verify private Storage bucket `chat-media` exists under **Storage**.
- [ ] Confirm **Realtime** is enabled on `messages`, `calls`, and `friendships`.
- [ ] (Optional for killed-app ringing) Deploy `supabase/functions/notify-call` and set `FCM_PROJECT_ID` and `FCM_ACCESS_TOKEN` secrets.

## 2. Running Locally
```powershell
flutter run --dart-define-from-file=.env
```
*(Ensure Windows Developer Mode is enabled if running on Windows: `start ms-settings:developers`.)*

## 3. Android Release
- [ ] Update `applicationId` in `android/app/build.gradle.kts` from `com.example.talku` to your unique reverse-domain ID.
- [ ] Confirm `minSdk = 24` and all permissions in `AndroidManifest.xml`.
- [ ] Configure release signing keystore in `android/key.properties`.
- [ ] Build: `flutter build appbundle --release --dart-define-from-file=.env`.
- [ ] (Optional) Place `google-services.json` in `android/app/` for FCM wake-up pushes.

## 4. iOS Release
- [ ] Update Bundle Identifier in Xcode (`ios/Runner.xcodeproj`).
- [ ] Verify `Info.plist` usage descriptions (`NSCameraUsageDescription`, `NSMicrophoneUsageDescription`, `NSPhotoLibraryUsageDescription`) and `UIBackgroundModes` (`voip`, `audio`, `fetch`, `remote-notification`).
- [ ] Enable **Push Notifications** and **Background Modes** capabilities in Xcode.
- [ ] (Optional) Place `GoogleService-Info.plist` in `ios/Runner/` and upload APNs Auth Key to Firebase.
- [ ] Build: `flutter build ipa --release --dart-define-from-file=.env`.

## 5. Cross-Platform Verification Matrix
- [ ] Auth: Sign Up (auto-creates `profiles` + `TALKU-XXXX` code), Sign In, Sign Out.
- [ ] Connect: Search friend by Name, Email, or Invite Code → Send Request → Accept.
- [ ] Chat: Text, Photo upload/signed-URL viewer, Voice Note record/playback, typing & online indicators, read receipts.
- [ ] Calls: Android ↔ Android, iOS ↔ iOS, Android ↔ iOS (Mute, Speaker, Video toggle, Flip camera, End call, Wi-Fi ↔ cellular handoff).
