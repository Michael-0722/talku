<div align="center">
  <img src="assets/icons/talku_icon.svg" alt="Talku logo" width="88" height="88" />
  <h1>Talku</h1>
  <p><strong>Private, lowkey 1-on-1 chat, audio calling, and video calling for iOS, Android &amp; Web.</strong></p>
  <p>
    <img src="https://img.shields.io/badge/Flutter-^3.13.5-02569B?logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Supabase-Auth%20%7C%20Realtime%20%7C%20Storage-3ECF8E?logo=supabase&logoColor=white" alt="Supabase" />
    <img src="https://img.shields.io/badge/WebRTC-P2P%20Audio%20%26%20Video-00C46A" alt="WebRTC" />
    <img src="https://img.shields.io/badge/Platform-iOS%20%7C%20Android%20%7C%20Web-0D2621" alt="Platforms" />
  </p>
</div>

---

**Talku** (*Talk + You*) is a minimal, private messaging and calling app built on a 100% free stack with zero per-minute call limits. No noisy feeds, no social clutter—just fast text, photos, voice notes, and peer-to-peer audio/video calls with the people you connect with.

## Features

- **Authentication & Profiles** — Email sign-up/sign-in via Supabase Auth with automatic profile creation, avatars, and a unique `TALKU-XXXX` invite code.
- **Private Connections & QR Codes** — Find and connect by name, email, invite code, or built-in QR code sharing and scanning (`mobile_scanner`).
- **Real-Time Messaging** — Instant 1-on-1 text chat with typing indicators, online presence, read receipts, and chat info details powered by Supabase Realtime.
- **Rich Media & Sound Effects** — Send and view photos stored in a private Supabase Storage bucket (signed URLs), record/play voice notes, and hear subtle in-app audio cues (send, receive, typing, seen, ringtone, ringback).
- **P2P Audio & Video Calls** — Direct WebRTC calls using Google STUN and Metered Open Relay TURN, with mute, speaker, camera toggle, camera flip, an active call overlay, and a high-contrast Midnight Pine call UI.
- **Incoming Calls & Notifications** — Native incoming-call UI via `flutter_callkit_incoming` on mobile (plus optional FCM v1 wake-ups via a Supabase Edge Function) and browser notifications on Web.
- **Light & Dark Themes** — Custom *Signal Mint* & *Midnight Pine* design system with persisted theme switching, respecting iOS HIG safe areas, Android Material 3, and responsive Web layouts.

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Framework** | Flutter (`sdk: ^3.13.5`) |
| **State Management** | `flutter_riverpod` |
| **Backend & Database** | Supabase (Auth, Postgres + RLS, Private Storage, Realtime, Edge Functions) |
| **Audio / Video Calling** | `flutter_webrtc` + Google STUN + Metered Open Relay TURN |
| **Push & Call UI** | `firebase_core`, `firebase_messaging`, `flutter_callkit_incoming` |
| **Media & QR** | `image_picker`, `record`, `just_audio`, `cached_network_image`, `flutter_svg`, `mobile_scanner` |
| **Web Hosting Configs** | Vercel (`vercel.json`) & Netlify (`netlify.toml`) |

## Project Structure

```text
talku/
├── assets/
│   ├── audio/                 # Ringtone, ringback & chat sound effects (.wav)
│   └── icons/                 # Brand icons (talku_icon.svg, talku_icon.png)
├── docs/                      # Specs & release checklist
├── lib/
│   ├── app.dart               # Root MaterialApp & routing shell
│   ├── main.dart              # App entry point & initialization
│   ├── core/
│   │   ├── config/            # Compile-time env configuration
│   │   ├── theme/             # Talku color tokens, light/dark themes & theme controller
│   │   ├── utils/             # Runtime permission helpers
│   │   └── widgets/           # Shared widgets (TalkuLogo, TalkuAvatar, TalkuQrCode)
│   ├── features/
│   │   ├── auth/              # Authentication repository & login UI
│   │   ├── calls/             # WebRTC, signaling, ring service, active overlay & call screens
│   │   ├── chat/              # Messages, presence, sounds, chat info, media viewer & voice notes
│   │   ├── connect/           # Friend search, invite codes, requests & QR scanner
│   │   └── profile/           # User profile screen & bottom sheet
│   └── services/              # Supabase, push/CallKit & web notification services
├── supabase/
│   ├── schema.sql             # Database schema, RLS policies & storage setup
│   └── functions/notify-call/ # Edge Function for FCM v1 incoming-call pushes
├── test/                      # Widget tests
├── web/                       # Flutter Web entry files
├── netlify.toml               # Netlify SPA rewrite & cache headers
└── vercel.json                # Vercel SPA rewrite & cache headers
```

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (`^3.13.5`)
- A [Supabase](https://supabase.com/) project
- Android Studio / Xcode for mobile builds, or Chrome for Web
- *(Optional)* A Firebase project for background incoming-call push notifications

### 1. Clone & Install Dependencies

```bash
git clone https://github.com/Michael-0722/talku.git
cd talku
flutter pub get
```

### 2. Configure Environment Variables

Copy `.env.example` to `.env` and fill in your credentials (never commit `.env`):

```bash
cp .env.example .env
```

```env
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-supabase-anon-key
TURN_URL=turn:a.relay.metered.ca:80
TURN_USERNAME=openrelayproject
TURN_CREDENTIAL=openrelayproject
```

### 3. Set Up Supabase

1. Run [`supabase/schema.sql`](supabase/schema.sql) in **Supabase Dashboard → SQL Editor**.
2. Confirm the tables exist: `profiles`, `friendships`, `messages`, `calls`.
3. Confirm the private Storage bucket `chat-media` exists under **Storage**.
4. Confirm **Realtime** is enabled for `messages`, `calls`, and `friendships`.

### 4. Run the App

Pass environment variables using `--dart-define-from-file`:

```bash
flutter run --dart-define-from-file=.env
```

To run in Chrome:

```bash
flutter run -d chrome --dart-define-from-file=.env
```

> **Windows tip:** Ensure Developer Mode is enabled if building on Windows (`start ms-settings:developers`).

## Optional: Background Call Ringing (FCM)

To wake mobile devices for incoming calls when the app is terminated:

1. Add `google-services.json` to `android/app/` and/or `GoogleService-Info.plist` to `ios/Runner/` (and upload your APNs Auth Key to Firebase).
2. Deploy the Edge Function:
   ```bash
   supabase functions deploy notify-call
   ```
3. Set the required secrets in **Supabase Dashboard → Edge Functions → Secrets**:
   - `FCM_PROJECT_ID` — Your Firebase project ID
   - `FCM_ACCESS_TOKEN` — OAuth2 access token for FCM v1

## Builds & Deployment

- **Android (App Bundle):**
  ```bash
  flutter build appbundle --release --dart-define-from-file=.env
  ```
- **iOS (IPA):**
  ```bash
  flutter build ipa --release --dart-define-from-file=.env
  ```
- **Web (Vercel / Netlify):**
  ```bash
  flutter build web --release --dart-define-from-file=.env
  ```
  Both [`vercel.json`](vercel.json) and [`netlify.toml`](netlify.toml) are preconfigured for SPA routing (`/* → /index.html`) and `no-cache` headers for `index.html` and `flutter_service_worker.js`.

See [`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md) for signing, bundle IDs, permissions, and the full cross-platform QA matrix.

## Documentation

- [`PRODUCT.md`](PRODUCT.md) — Product brief & UX principles
- [`DESIGN.md`](DESIGN.md) — Brand mark, color tokens, spacing & typography
- [`docs/TALKU_SPEC.md`](docs/TALKU_SPEC.md) — Technical specification
- [`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md) — iOS & Android release checklist
