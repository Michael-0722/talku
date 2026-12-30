import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_theme.dart';
import 'package:talku/core/theme/theme_controller.dart';
import 'package:talku/features/auth/data/auth_repository.dart';
import 'package:talku/features/auth/presentation/login_screen.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/presentation/active_call_overlay.dart';
import 'package:talku/features/calls/presentation/incoming_call_dialog.dart';
import 'package:talku/features/chat/data/chat_repository.dart';
import 'package:talku/features/chat/presentation/messages_home_screen.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';
import 'package:talku/services/web_notification_service.dart';

/// Root widget configuring Talku's adaptive Light/Dark theme, auth gate,
/// and incoming CallKit deep-link routing.
class TalkuApp extends StatefulWidget {
  const TalkuApp({super.key});

  @override
  State<TalkuApp> createState() => _TalkuAppState();
}

class _TalkuAppState extends State<TalkuApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _authRepo = AuthRepository();
  final _callRepo = CallRepository();
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _incomingCallsChannel;
  RealtimeChannel? _webMessagesChannel;
  RealtimeChannel? _webFriendRequestsChannel;
  bool _showingIncomingCall = false;
  String? _signedInUserName;
  String? _listeningUserId;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.isReady) {
      final user = _authRepo.currentUser;
      if (user != null) {
        _signedInUserName = _resolveName(user);
        _registerPushListeners(user.id);
      }
      _authSub = _authRepo.authStateChanges.listen((state) {
        if (!mounted) return;
        final user = state.session?.user;
        setState(() {
          _signedInUserName = user != null ? _resolveName(user) : null;
        });
        if (user != null) {
          _registerPushListeners(user.id);
        } else {
          _listeningUserId = null;
          unawaited(SupabaseService.removeChannel(_incomingCallsChannel));
          _incomingCallsChannel = null;
          unawaited(SupabaseService.removeChannel(_webMessagesChannel));
          _webMessagesChannel = null;
          unawaited(SupabaseService.removeChannel(_webFriendRequestsChannel));
          _webFriendRequestsChannel = null;
        }
      });
    }
  }

  void _registerPushListeners(String userId) {
    if (_listeningUserId == userId && _incomingCallsChannel != null) return;
    _listeningUserId = userId;

    unawaited(WebNotificationService.requestPermission());

    unawaited(SupabaseService.removeChannel(_incomingCallsChannel));
    _incomingCallsChannel = _callRepo.subscribeIncomingCalls(
      onIncomingCall: _showInAppIncomingCall,
    );

    unawaited(SupabaseService.removeChannel(_webMessagesChannel));
    _webMessagesChannel = SupabaseService.client
        .channel('web-msg-notify:$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: userId,
          ),
          callback: (payload) async {
            final row = payload.newRecord;
            if (row['sender_id'] == userId) return;
            final body = (row['content'] as String?)?.trim();
            final senderId = row['sender_id'] as String?;
            String senderName = 'New message';
            if (senderId != null && senderId.isNotEmpty) {
              try {
                final profile = await SupabaseService.client
                    .from('profiles')
                    .select('display_name')
                    .eq('id', senderId)
                    .maybeSingle();
                final name = (profile?['display_name'] as String?)?.trim();
                if (name != null && name.isNotEmpty) senderName = name;
              } catch (_) {}
            }
            WebNotificationService.show(
              title: senderName,
              body: (body != null && body.isNotEmpty)
                  ? body
                  : 'Sent you a message',
              tag: 'talku-msg-${row['id'] ?? ''}',
            );
          },
        )
        .subscribe();

    unawaited(SupabaseService.removeChannel(_webFriendRequestsChannel));
    _webFriendRequestsChannel = SupabaseService.client
        .channel('web-friend-req-notify:$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'friendships',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'addressee_id',
            value: userId,
          ),
          callback: (payload) async {
            final row = payload.newRecord;
            if (row['status'] != 'pending') return;
            final requesterId = row['requester_id'] as String?;
            String requesterName = 'Someone';
            if (requesterId != null && requesterId.isNotEmpty) {
              try {
                final profile = await SupabaseService.client
                    .from('profiles')
                    .select('display_name')
                    .eq('id', requesterId)
                    .maybeSingle();
                final name = (profile?['display_name'] as String?)?.trim();
                if (name != null && name.isNotEmpty) requesterName = name;
              } catch (_) {}
            }
            WebNotificationService.show(
              title: 'New friend request',
              body: '$requesterName wants to connect on Talku',
              tag: 'talku-req-${row['id'] ?? ''}',
            );
          },
        )
        .subscribe();

    PushCallkitService.registerListeners(
      onCallAccepted: _openIncomingCallScreen,
      onCallDeclined: (call) {
        if (call.callId.isNotEmpty) {
          _callRepo.updateCallStatus(callId: call.callId, status: 'declined');
        }
      },
    );
  }

  void _openIncomingCallScreen(IncomingCallData call) {
    ActiveCallController.instance.startCall(
      ActiveCallSession(
        callId: call.callId,
        partnerId: call.callerId,
        partnerName: call.callerName,
        isVideo: call.isVideo,
        isCaller: false,
      ),
    );
  }

  void _showInAppIncomingCall(IncomingCallData call) {
    WebNotificationService.show(
      title: 'Incoming ${call.isVideo ? 'video' : 'voice'} call',
      body: '${call.callerName} is calling you on Talku',
      tag: 'talku-call-${call.callId}',
    );

    if (_showingIncomingCall) return;
    final navContext = _navigatorKey.currentContext;
    if (navContext == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showInAppIncomingCall(call);
      });
      return;
    }
    _showingIncomingCall = true;

    showDialog<void>(
      context: navContext,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (dialogContext) => IncomingCallDialog(
        call: call,
        onAccept: () {
          Navigator.of(dialogContext).pop();
          _showingIncomingCall = false;
          _openIncomingCallScreen(call);
        },
        onDecline: () {
          Navigator.of(dialogContext).pop();
          _showingIncomingCall = false;
          if (call.callId.isNotEmpty) {
            _callRepo.updateCallStatus(
              callId: call.callId,
              status: 'declined',
            );
          }
        },
      ),
    ).whenComplete(() => _showingIncomingCall = false);
  }

  String _resolveName(User user) {
    final metaName = user.userMetadata?['display_name'] as String?;
    if (metaName != null && metaName.trim().isNotEmpty) return metaName.trim();
    return (user.email ?? 'You').split('@').first;
  }

  @override
  void dispose() {
    _authSub?.cancel();
    unawaited(SupabaseService.removeChannel(_incomingCallsChannel));
    unawaited(SupabaseService.removeChannel(_webMessagesChannel));
    unawaited(SupabaseService.removeChannel(_webFriendRequestsChannel));
    _incomingCallsChannel = null;
    _webMessagesChannel = null;
    _webFriendRequestsChannel = null;
    PushCallkitService.dispose();
    super.dispose();
  }

  Future<void> _signOut() async {
    _listeningUserId = null;
    try {
      await SupabaseService.removeChannel(_incomingCallsChannel);
      _incomingCallsChannel = null;
      await SupabaseService.removeChannel(_webMessagesChannel);
      _webMessagesChannel = null;
      await SupabaseService.removeChannel(_webFriendRequestsChannel);
      _webFriendRequestsChannel = null;
      await PushCallkitService.endAllCalls();
      ChatRepository.clearCache();
      await _authRepo.signOut();
    } finally {
      if (mounted) setState(() => _signedInUserName = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) => MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'Talku',
        debugShowCheckedModeBanner: false,
        theme: TalkuTheme.light,
        darkTheme: TalkuTheme.dark,
        themeMode: ThemeController.instance.mode,
        builder: (context, child) {
          final content = ActiveCallHost(
            child: child ?? const SizedBox.shrink(),
          );
          final media = MediaQuery.of(context);
          // Desktop uses full-width SeaTalk-style layouts for both login and app.
          if (media.size.width <= 600 || media.size.width >= 900) {
            return content;
          }
          final isDark = Theme.of(context).brightness == Brightness.dark;
          const maxWidth = 480.0;
          return ColoredBox(
            color: isDark ? const Color(0xFF080A0C) : const Color(0xFFF2F4F6),
            child: Center(
              child: Container(
                width: maxWidth,
                height: media.size.height,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    vertical: BorderSide(
                      color: isDark
                          ? const Color(0xFF252A30)
                          : const Color(0xFFE7EAEE),
                    ),
                  ),
                ),
                child: MediaQuery(
                  data: media.copyWith(
                    size: Size(maxWidth, media.size.height),
                  ),
                  child: content,
                ),
              ),
            ),
          );
        },
        home: _signedInUserName != null
            ? MessagesHomeScreen(
                currentUserName: _signedInUserName!,
                onSignOut: _signOut,
              )
            : LoginScreen(
                onSignedIn: (name) {
                  if (!SupabaseService.isReady) {
                    setState(() => _signedInUserName = name);
                  }
                },
              ),
      ),
    );
  }
}
