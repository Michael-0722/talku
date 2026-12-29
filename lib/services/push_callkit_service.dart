import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:talku/services/supabase_service.dart';
import 'package:uuid/uuid.dart';

/// Parsed payload for an accepted incoming call.
class IncomingCallData {
  const IncomingCallData({
    required this.callId,
    required this.callerId,
    required this.callerName,
    required this.isVideo,
  });

  final String callId;
  final String callerId;
  final String callerName;
  final bool isVideo;
}

/// Top-level FCM background handler (runs in its own isolate when app is killed/backgrounded).
@pragma('vm:entry-point')
Future<void> talkuFirebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Firebase may already be initialized or awaiting platform config files.
  }
  if (message.data['type'] == 'incoming_call') {
    await PushCallkitService.showIncomingCall(message.data);
  }
}

/// Manages Firebase Messaging tokens and native iOS/Android CallKit UI.
class PushCallkitService {
  static bool _firebaseReady = false;
  static StreamSubscription<CallEvent?>? _callkitSub;
  static StreamSubscription<String>? _tokenSub;

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Attempts to initialize Firebase (safe no-op if platform config files aren't added yet).
  static Future<bool> initializeFirebase() async {
    if (!_isMobile || _firebaseReady) return _firebaseReady;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(talkuFirebaseBackgroundHandler);
      _firebaseReady = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Requests notification permissions, saves `fcm_token` to `public.profiles`,
  /// and listens for foreground incoming calls and CallKit actions.
  static Future<void> registerListeners({
    required void Function(IncomingCallData call) onCallAccepted,
    required void Function(IncomingCallData call) onCallDeclined,
  }) async {
    if (!_isMobile) return;
    // Always listen to CallKit events (accept/decline/timeout).
    await _callkitSub?.cancel();
    _callkitSub = FlutterCallkitIncoming.onEvent.listen((event) {
      if (event == null) return;
      switch (event) {
        case CallEventActionCallAccept(:final callKitParams):
          final extra = callKitParams.extra;
          if (extra == null) return;
          onCallAccepted(_fromExtra(extra));
        case CallEventActionCallDecline(:final callKitParams):
          final extra = callKitParams.extra;
          if (extra == null) return;
          onCallDeclined(_fromExtra(extra));
        case CallEventActionCallTimeout(:final id):
          onCallDeclined(
            IncomingCallData(
              callId: id,
              callerId: '',
              callerName: '',
              isVideo: false,
            ),
          );
        default:
          break;
      }
    });

    if (!_firebaseReady) return;

    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);

    final token = await messaging.getToken();
    if (token != null) {
      await _saveFcmToken(token);
    }

    await _tokenSub?.cancel();
    _tokenSub = messaging.onTokenRefresh.listen(_saveFcmToken);

    FirebaseMessaging.onMessage.listen((message) {
      if (message.data['type'] == 'incoming_call') {
        showIncomingCall(message.data);
      }
    });
  }

  static IncomingCallData _fromExtra(Map<String, dynamic> extra) {
    return IncomingCallData(
      callId: (extra['call_id'] as String?) ?? '',
      callerId: (extra['caller_id'] as String?) ?? '',
      callerName: (extra['caller_name'] as String?) ?? 'Friend',
      isVideo: extra['call_type'] == 'video',
    );
  }

  static Future<void> _saveFcmToken(String token) async {
    if (!SupabaseService.isReady) return;
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return;

    await SupabaseService.client
        .from('profiles')
        .update({
          'fcm_token': token,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', userId);
  }

  /// Displays the native incoming-call screen on iOS (CallKit) / Android (ConnectionService).
  static Future<void> showIncomingCall(Map<String, dynamic> data) async {
    final callId = (data['call_id'] as String?) ?? const Uuid().v4();
    final callerName = (data['caller_name'] as String?) ?? 'Talku Call';
    final isVideo = data['call_type'] == 'video';

    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'Talku',
      handle: isVideo ? 'Video Call' : 'Audio Call',
      type: isVideo ? 1 : 0,
      duration: 45000,
      extra: data,
      android: const AndroidParams(
        isCustomNotification: true,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#081412',
        actionColor: '#00C46A',
        textColor: '#EEF6F3',
      ),
      ios: const IOSParams(
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
      ),
    );

    await FlutterCallkitIncoming.showCallkitIncoming(params);
  }

  /// Triggers the `notify-call` Supabase Edge Function to ring the callee's device.
  static Future<void> notifyIncomingCall({
    required String callId,
    required String calleeId,
    required String callerName,
    required bool isVideo,
  }) async {
    if (!SupabaseService.isReady) return;
    final callerId = SupabaseService.client.auth.currentUser?.id;
    if (callerId == null) return;

    try {
      await SupabaseService.client.functions.invoke(
        'notify-call',
        body: {
          'call_id': callId,
          'caller_id': callerId,
          'caller_name': callerName,
          'callee_id': calleeId,
          'call_type': isVideo ? 'video' : 'audio',
        },
      );
    } catch (_) {
      // Edge Function may not be deployed yet; foreground signaling still works.
    }
  }

  static Future<void> endAllCalls() async {
    if (!_isMobile || !SupabaseService.isReady) return;
    try {
      await FlutterCallkitIncoming.endAllCalls().timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {}
  }

  static Future<void> dispose() async {
    await _callkitSub?.cancel();
    await _tokenSub?.cancel();
    _callkitSub = null;
    _tokenSub = null;
  }
}
