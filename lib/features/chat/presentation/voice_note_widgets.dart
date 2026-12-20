import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:talku/core/theme/talku_colors.dart';

/// Parsed duration + optional real waveform peaks stored in `messages.content`
/// using the compact format `0:07|0.18,0.62,0.91,...` (no schema change needed).
class VoiceNoteMeta {
  const VoiceNoteMeta({
    required this.durationLabel,
    required this.durationSeconds,
    this.peaks,
  });

  final String durationLabel;
  final int durationSeconds;
  final List<double>? peaks;

  static String encode(String durationLabel, List<double> peaks) {
    final compact = peaks.map((p) => p.clamp(0.1, 1.0).toStringAsFixed(2)).join(',');
    return '$durationLabel|$compact';
  }

  static VoiceNoteMeta parse(String raw) {
    final parts = raw.split('|');
    final label = parts.first.trim().isNotEmpty ? parts.first.trim() : '0:00';
    int seconds = 0;
    final timeParts = label.split(':');
    if (timeParts.length == 2) {
      final m = int.tryParse(timeParts[0]) ?? 0;
      final s = int.tryParse(timeParts[1]) ?? 0;
      seconds = m * 60 + s;
    }

    List<double>? peaks;
    if (parts.length > 1 && parts[1].trim().isNotEmpty) {
      final parsed = parts[1]
          .split(',')
          .map((e) => double.tryParse(e.trim()))
          .whereType<double>()
          .map((e) => e.clamp(0.1, 1.0))
          .toList();
      if (parsed.length >= 4) {
        peaks = parsed;
      }
    }

    return VoiceNoteMeta(
      durationLabel: label,
      durationSeconds: seconds,
      peaks: peaks,
    );
  }
}

/// Messenger-style inline recording pill:
/// Trash (discard) | [ Pause/Resume | Live Waveform | Timer ] | Send
class MessengerRecordingBar extends StatelessWidget {
  const MessengerRecordingBar({
    super.key,
    required this.elapsedLabel,
    required this.isPaused,
    required this.amplitudes,
    required this.onCancel,
    required this.onTogglePause,
    required this.onSend,
  });

  final String elapsedLabel;
  final bool isPaused;
  final List<double> amplitudes;
  final VoidCallback onCancel;
  final VoidCallback onTogglePause;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 40,
          height: 40,
          child: IconButton(
            tooltip: 'Delete Recording',
            onPressed: onCancel,
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: TalkuColors.coralRed,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: isPaused
                  ? TalkuColors.darkIncomingBubble
                  : TalkuColors.signalMint,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                InkWell(
                  onTap: onTogglePause,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: isPaused
                          ? TalkuColors.signalMint
                          : Colors.white.withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPaused ? Icons.mic_rounded : Icons.pause_rounded,
                      size: 18,
                      color: TalkuColors.darkCanvas,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final amp in amplitudes)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: 2.6,
                          height: (4 + amp * 18).clamp(4.0, 22.0),
                          decoration: BoxDecoration(
                            color: isPaused
                                ? TalkuColors.darkMutedInk
                                : TalkuColors.darkCanvas.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: isPaused ? 0.12 : 0.92),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    elapsedLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isPaused
                          ? TalkuColors.darkPrimaryInk
                          : TalkuColors.darkCanvas,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 42,
          height: 42,
          child: IconButton.filled(
            tooltip: 'Send Voice Note',
            onPressed: onSend,
            style: IconButton.styleFrom(
              backgroundColor: TalkuColors.signalMint,
              foregroundColor: TalkuColors.darkCanvas,
            ),
            icon: const Icon(Icons.send_rounded, size: 19),
          ),
        ),
      ],
    );
  }
}

/// Messenger-style voice message bubble with Play/Pause button,
/// real recorded waveform bars (dynamic width scaled by duration),
/// scrubbing, and real duration label.
class MessengerVoiceBubble extends StatelessWidget {
  const MessengerVoiceBubble({
    super.key,
    required this.messageId,
    required this.isMe,
    required this.isPlaying,
    required this.progress,
    required this.rawMeta,
    required this.onTogglePlay,
    required this.onSeek,
  });

  final String messageId;
  final bool isMe;
  final bool isPlaying;
  final double progress;
  final String rawMeta;
  final VoidCallback onTogglePlay;
  final void Function(double fraction) onSeek;

  List<double> _resampleBars(List<double> source, int targetCount) {
    if (source.length == targetCount) return source;
    final out = <double>[];
    for (var i = 0; i < targetCount; i++) {
      final idx = ((i / (targetCount - 1)) * (source.length - 1)).round();
      out.add(source[idx]);
    }
    return out;
  }

  List<double> _fallbackBars(int count) {
    final rng = math.Random(messageId.hashCode);
    return List<double>.generate(count, (i) {
      final env = math.sin((i / (count - 1)) * math.pi) * 0.5 + 0.5;
      return (0.18 + rng.nextDouble() * 0.82) * env;
    });
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final meta = VoiceNoteMeta.parse(rawMeta);

    // Dynamic width & bar count scaled by actual recording duration.
    final clampedSecs = meta.durationSeconds.clamp(1, 30);
    final bubbleWidth = (160.0 + (clampedSecs / 30.0) * 104.0).clamp(164.0, 264.0);
    final barCount = (14 + (clampedSecs / 30.0) * 16).round().clamp(14, 30);
    final bars = meta.peaks != null
        ? _resampleBars(meta.peaks!, barCount)
        : _fallbackBars(barCount);

    final activeBarColor = TalkuColors.signalMint;
    final inactiveBarColor = (isMe ? surface.outgoingText : surface.mutedText)
        .withValues(alpha: 0.30);

    return SizedBox(
      width: bubbleWidth,
      child: Row(
        children: [
          InkWell(
            onTap: onTogglePlay,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: TalkuColors.signalMint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: TalkuColors.darkCanvas,
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                void seekAt(Offset localPos) {
                  final frac =
                      (localPos.dx / constraints.maxWidth).clamp(0.0, 1.0);
                  onSeek(frac);
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekAt(d.localPosition),
                  onHorizontalDragUpdate: (d) => seekAt(d.localPosition),
                  child: SizedBox(
                    height: 28,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        for (var i = 0; i < bars.length; i++)
                          Container(
                            width: 2.5,
                            height: 4 + bars[i] * 20,
                            decoration: BoxDecoration(
                              color: (i / bars.length) <= progress
                                  ? activeBarColor
                                  : inactiveBarColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 10),
          Text(
            meta.durationLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isMe
                  ? surface.outgoingText.withValues(alpha: 0.85)
                  : surface.mutedText,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
