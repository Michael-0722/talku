import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/services/push_callkit_service.dart';

/// In-app incoming call dialog triggered by Supabase Realtime when Talku is open.
class IncomingCallDialog extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: TalkuColors.darkSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: TalkuColors.darkBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: TalkuColors.signalMint.withValues(alpha: 0.45),
                  width: 3,
                ),
              ),
              child: CircleAvatar(
                radius: 36,
                backgroundColor: TalkuColors.darkOutgoingBubble,
                child: Text(
                  call.callerName.isNotEmpty
                      ? call.callerName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: TalkuColors.darkPrimaryInk,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              call.callerName,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: TalkuColors.darkPrimaryInk,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              call.isVideo ? 'Incoming Video Call...' : 'Incoming Audio Call...',
              style: const TextStyle(
                fontSize: 13,
                color: TalkuColors.signalMint,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 24),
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
                        onPressed: onDecline,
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
                        onPressed: onAccept,
                        style: IconButton.styleFrom(
                          backgroundColor: TalkuColors.signalMint,
                          foregroundColor: TalkuColors.darkCanvas,
                        ),
                        icon: Icon(
                          call.isVideo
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
    );
  }
}
