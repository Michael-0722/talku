import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/data/call_ring_service.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';

/// In-app incoming call dialog triggered by Supabase Realtime when Talku is open.
class IncomingCallDialog extends StatefulWidget {
  const IncomingCallDialog({
    super.key,
    required this.call,
    required this.onAccept,
    required this.onDecline,
  });

  final IncomingCallData call;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<IncomingCallDialog> createState() => _IncomingCallDialogState();
}

class _IncomingCallDialogState extends State<IncomingCallDialog> {
  final _ringService = CallRingService();
  final _callRepo = CallRepository();
  RealtimeChannel? _callStatusChannel;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ringService.startRingtone());
    if (widget.call.callId.isNotEmpty) {
      _callStatusChannel = _callRepo.subscribeCallStatus(
        callId: widget.call.callId,
        subscriberTag: 'dialog',
        onStatusChanged: (status) {
          if (!mounted || _dismissed) return;
          if (status == 'missed' || status == 'ended' || status == 'declined') {
            _dismissed = true;
            unawaited(_ringService.stop());
            Navigator.of(context).maybePop();
          }
        },
      );
    }
  }

  @override
  void dispose() {
    unawaited(SupabaseService.removeChannel(_callStatusChannel));
    _callStatusChannel = null;
    unawaited(_ringService.dispose());
    super.dispose();
  }

  void _handleDecline() {
    if (_dismissed) return;
    _dismissed = true;
    unawaited(_ringService.stop());
    widget.onDecline();
  }

  void _handleAccept() {
    if (_dismissed) return;
    _dismissed = true;
    unawaited(_ringService.stop());
    widget.onAccept();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: TalkuColors.darkSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: TalkuColors.darkBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TalkuAvatar(name: widget.call.callerName, radius: 40),
            const SizedBox(height: 16),
            Text(
              widget.call.callerName,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: TalkuColors.darkPrimaryInk,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.call.isVideo
                  ? 'Incoming video call'
                  : 'Incoming audio call',
              style: const TextStyle(
                fontSize: 13.5,
                color: TalkuColors.darkMutedInk,
              ),
            ),
            const SizedBox(height: 26),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 56,
                      height: 56,
                      child: IconButton.filled(
                        onPressed: _handleDecline,
                        style: IconButton.styleFrom(
                          backgroundColor: TalkuColors.coralRed,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.call_end_rounded),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Decline',
                      style: TextStyle(
                        fontSize: 12,
                        color: TalkuColors.darkMutedInk,
                      ),
                    ),
                  ],
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 56,
                      height: 56,
                      child: IconButton.filled(
                        onPressed: _handleAccept,
                        style: IconButton.styleFrom(
                          backgroundColor: TalkuColors.deepEmerald,
                          foregroundColor: Colors.white,
                        ),
                        icon: Icon(
                          widget.call.isVideo
                              ? Icons.videocam_rounded
                              : Icons.call_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Accept',
                      style: TextStyle(
                        fontSize: 12,
                        color: TalkuColors.darkMutedInk,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}
