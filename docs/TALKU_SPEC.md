# Talku — Master Application Specification

**Talku** (*Talk + You*) is a private chat, audio call, and video call application built with **Flutter**, **Supabase**, and **WebRTC**, with **zero per-minute call limits** on **iOS and Android**.

---

## 1. Tech Stack

| Layer | Technology | Role |
| :--- | :--- | :--- |
| **Mobile App** | Flutter + `flutter_riverpod` | Cross-platform UI & state management (iOS / Android) |
| **Backend & DB** | Supabase (Free Tier) | Auth, PostgreSQL + RLS, Private Storage, Realtime, Edge Functions |
| **Calling Engine** | `flutter_webrtc` | Unlimited 1-on-1 peer-to-peer audio & video calls |
| **Signaling** | Supabase Realtime Broadcast | Exchanging SDP offers/answers and ICE candidates |
| **NAT Traversal** | `stun:stun.l.google.com:19302` + Metered Open Relay TURN | Direct P2P with free TURN fallback on strict networks |
| **Background Ringing** | `firebase_messaging` + `flutter_callkit_incoming` | Native incoming-call UI when app is backgrounded or killed |

---

## 2. Brand Identity, App Icon & Color Palette

### App Icon — **Happy Wink Bubble**
- Stored at `assets/icons/talku_icon.svg`
- A plump **Signal Mint** (`#00C46A`) speech bubble with a shiny left eye, happy winking right eye, rosy **Blush Pink** (`#FF8FA3`) cheeks, and a gentle smile in **Pine Charcoal** (`#0D2621`).
- Wordmark: **`Talk`** (`#0D2621` light / `#EEF6F3` dark) + **`u`** (`#00C46A`).

### Color Tokens
| Token | Hex | Role |
| :--- | :--- | :--- |
| `signalMint` | `#00C46A` | Primary CTA, online dot, active call accent |
| `deepEmerald` | `#008A4B` | Accessible green text/icons on light surfaces |
| `pineCharcoal` | `#0D2621` | Primary text in Light Mode |
| `sageSlate` | `#5A706A` | Timestamps & muted text in Light Mode |
| `coralRed` | `#E5484D` | End call, decline, missed call, Sign Out |
| `warmAmber` | `#F5A623` | Reconnecting / weak network |
| `blushPink` | `#FF8FA3` | Brand icon cheek accent |

| Surface | Light Mode | Dark Mode (Midnight Pine) |
| :--- | :--- | :--- |
| **Canvas** | `#F7FAF8` | `#081412` |
| **Elevated Surface** | `#FFFFFF` | `#10221E` |
| **Border / Divider** | `#E4ECE8` | `#1E3832` |
| **Incoming Bubble** | `#FFFFFF` | `#162C27` |
| **Outgoing Bubble** | `#DCFCEB` (text `#0D2621`) | `#0E4D37` (text `#F2FBF7`) |
| **Primary / Muted Ink** | `#0D2621` / `#5A706A` | `#EEF6F3` / `#8BA69E` |

---

## 3. Rearranged Application Flow

```mermaid
flowchart TD
    Launch["App Launch / Cold Start"] --> Gate{"Session & CallKit Gate"}
    Gate -->|"Unauthenticated"| Auth["Auth Screen (Sign In / Create Account)"]
    Auth -->|"Success"| Home["Messages Home"]
    Gate -->|"Authenticated"| Home
    Gate -->|"Accepted Incoming CallKit"| Call["Active Call Screen (Audio / Video)"]

    Home -->|"Tap + Add Friend"| Connect["Add Friend & Requests Screen"]
    Connect -->|"Accept Connection"| Home
    Home -->|"Tap Avatar"| Profile["Profile Page (Full-Screen)"]
    Profile -->|"Sign Out"| Auth
    Home -->|"Tap Friend or Chat Thread"| Chat["1-on-1 Chat Screen"]

    Chat -->|"Tap Audio / Video Call"| Call
    Chat -->|"Tap Photo"| Viewer["Full-Screen Media Viewer"]
    Call -->|"End / Decline / Timeout"| Chat
```

### Key Screen Responsibilities
1. **Auth (`LoginScreen`)**: Segmented **Sign In / Create Account** toggle with Display Name, Email, Password, and Confirm Password validation.
2. **Messages Home (`MessagesHomeScreen`)**:
   - Search bar filtering both the horizontal **Friends strip** and **Chat threads**.
   - **All / Unread** filter pills.
   - `+` Add Friend action & top-right **Profile** avatar.
3. **Add Friend & Requests (`ConnectScreen`)**: Search by Name, Email, or Invite Code (`TALKU-XXXX`), share your Invite Code, and Accept/Decline incoming requests.
4. **1-on-1 Chat (`ChatScreen`)**: Live text, photo sharing (+ `MediaViewerScreen`), voice notes, typing/online presence, and Audio/Video call triggers.
5. **Call (`CallScreen`)**: Always Midnight Pine (`#081412`), draggable local PiP for video, Mute / Speaker / Video / Flip / End controls, P2P via `flutter_webrtc`.
6. **Profile (`ProfileScreen`)**: Full-screen grouped settings (Display Name, Status/Bio, Microphone/Camera/Background Ringing status) and Sign Out.

---

## 4. Database Schema (Supabase)
- `profiles`: `id` (uuid PK -> `auth.users`), `display_name`, `email`, `bio`, `avatar_url`, `invite_code` (text unique), `fcm_token`, `voip_token`, `updated_at`.
- `friendships`: `id` (uuid PK), `requester_id` -> `profiles.id`, `addressee_id` -> `profiles.id`, `status` (`pending` | `accepted` | `declined`), `created_at`.
- `messages`: `id` (uuid PK), `sender_id` -> `profiles.id`, `receiver_id` -> `profiles.id`, `content`, `media_url`, `media_type` (`text` | `image` | `audio`), `read_at`, `created_at`.
- `calls`: `id` (uuid PK), `caller_id` -> `profiles.id`, `callee_id` -> `profiles.id`, `call_type` (`audio` | `video`), `status` (`ringing` | `active` | `ended` | `missed` | `declined`), `started_at`, `ended_at`.
