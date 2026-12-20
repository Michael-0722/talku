# Talku — Product Brief

**Talku** (*Talk + You*) is a private, lowkey 1-on-1 chat, audio call, and video call mobile app for **iOS and Android**, built for exactly **two authorized users** with zero per-minute call limits and a 100% free stack.

## Core Stack
- **Frontend**: Flutter (`flutter_riverpod` for state management)
- **Backend**: Supabase (Auth, Postgres + RLS, Private Storage, Realtime Postgres Changes, Presence, Broadcast, Edge Functions)
- **Calling**: `flutter_webrtc` (P2P audio & video) + Google STUN + Metered Open Relay TURN
- **Background Ringing**: `firebase_messaging` + `flutter_callkit_incoming`

## UX Principles
- **Private & Intimate**: Only the two paired users exist — no noisy feeds, tabs, or social clutter.
- **Instant & Calm**: Fast message delivery, clear online/typing indicators, and one-tap audio/video calling.
- **Cross-Platform Native Respect**: Respects iOS safe areas, Cupertino/HIG conventions, Android Material 3, system back gestures, and native CallKit/ConnectionService incoming-call UI.
