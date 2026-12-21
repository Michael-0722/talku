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
  bool _showingIncomingCall = false;
  String? _signedInUserName;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.isReady) {
      final user = _authRepo.currentUser;
      if (user != null) {
        _signedInUserName = _resolveName(user);
        _registerPushListeners();
      }
      _authSub = _authRepo.authStateChanges.listen((state) {
        if (!mounted) return;
        final user = state.session?.user;
        setState(() {
          _signedInUserName = user != null ? _resolveName(user) : null;
        });
        if (user != null) {
          _registerPushListeners();
        }
      });
    }
  }

  void _registerPushListeners() {
    _incomingCallsChannel?.unsubscribe();
    _incomingCallsChannel = _callRepo.subscribeIncomingCalls(
      onIncomingCall: _showInAppIncomingCall,
    );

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
    final navContext = _navigatorKey.currentContext;
    if (navContext == null || _showingIncomingCall) return;
    _showingIncomingCall = true;

    showDialog<void>(
      context: navContext,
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
    ).then((_) => _showingIncomingCall = false);
  }

  String _resolveName(User user) {
    final metaName = user.userMetadata?['display_name'] as String?;
    if (metaName != null && metaName.trim().isNotEmpty) return metaName.trim();
    return (user.email ?? 'You').split('@').first;
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _incomingCallsChannel?.unsubscribe();
    PushCallkitService.dispose();
    super.dispose();
  }

  Future<void> _signOut() async {
    await _incomingCallsChannel?.unsubscribe();
    _incomingCallsChannel = null;
    await PushCallkitService.endAllCalls();
    ChatRepository.clearCache();
    await _authRepo.signOut();
    if (mounted) setState(() => _signedInUserName = null);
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
        builder: (context, child) => ActiveCallHost(
          child: child ?? const SizedBox.shrink(),
        ),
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
