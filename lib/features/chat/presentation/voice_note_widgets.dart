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
    final compact =
        peaks.map((p) => p.clamp(0.1, 1.0).toStringAsFixed(2)).join(',');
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

/// Inline recording bar:
/// Trash (discard) | [ Pause/Resume | Live Pill Waveform | Timer ] | Send
class MessengerRecordingBar extends StatelessWidget {
  const MessengerRecordingBar({
    super.key,
    required this.elapsedLabel,
    required this.isPaused,
    required this.amplitudes,
    required this.onCancel,
    required this.onTogglePause,
    required this.onSend,
    this.accentColor = TalkuColors.deepEmerald,
  });

  final String elapsedLabel;
  final bool isPaused;
  final List<double> amplitudes;
  final VoidCallback onCancel;
  final VoidCallback onTogglePause;
  final VoidCallback onSend;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;

    return Row(
      children: [
        SizedBox(
          width: 38,
          height: 38,
          child: IconButton(
            tooltip: 'Delete Recording',
            padding: EdgeInsets.zero,
            onPressed: onCancel,
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: TalkuColors.coralRed,
              size: 21,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Container(
            height: 40,
            padding: const EdgeInsets.only(left: 6, right: 12),
            decoration: BoxDecoration(
              color: isPaused ? surface.subtleSurface : accentColor,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                InkWell(
                  onTap: onTogglePause,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isPaused ? accentColor : Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPaused ? Icons.mic_rounded : Icons.pause_rounded,
                      size: 16,
                      color: isPaused ? Colors.white : accentColor,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final amp in amplitudes)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          width: 3.2,
                          height: (5 + amp * 17).clamp(5.0, 22.0),
                          decoration: BoxDecoration(
                            color: isPaused
                                ? surface.mutedText
                                : Colors.white.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  elapsedLabel,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isPaused
                        ? Theme.of(context).colorScheme.onSurface
                        : Colors.white,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 38,
          height: 38,
          child: IconButton.filled(
            tooltip: 'Send Voice Note',
            onPressed: onSend,
            style: IconButton.styleFrom(
              backgroundColor: accentColor,
              foregroundColor: Colors.white,
              padding: EdgeInsets.zero,
            ),
            icon: const Icon(Icons.send_rounded, size: 18),
          ),
        ),
      ],
    );
  }
}

/// Voice message bubble with circular Play/Pause button,
/// pill-rounded recorded waveform bars, scrubbing, and duration label.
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
    this.accentColor = TalkuColors.deepEmerald,
    this.foregroundColor,
  });

  final String messageId;
  final bool isMe;
  final bool isPlaying;
  final double progress;
  final String rawMeta;
  final VoidCallback onTogglePlay;
  final void Function(double fraction) onSeek;
  final Color accentColor;
  final Color? foregroundColor;

  List<double> _resampleBars(List<double> source, int targetCount) {
    if (source.isEmpty) return List<double>.filled(targetCount, 0.2);
    if (source.length == targetCount) return source;
    final out = <double>[];
    final bucketSize = source.length / targetCount;
    for (var i = 0; i < targetCount; i++) {
      final start = (i * bucketSize).floor();
      final end = ((i + 1) * bucketSize).ceil().clamp(start + 1, source.length);
      double maxPeak = 0.14;
      for (var j = start; j < end; j++) {
        if (source[j] > maxPeak) maxPeak = source[j];
      }
      out.add(maxPeak);
    }
    return out;
  }

  List<double> _fallbackBars(int count) {
    final rng = math.Random(messageId.hashCode);
    return List<double>.generate(count, (i) {
      final env = math.sin((i / (count - 1)) * math.pi) * 0.45 + 0.55;
      return (0.24 + rng.nextDouble() * 0.76) * env;
    });
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).extension<TalkuSurfaceTheme>()!;
    final meta = VoiceNoteMeta.parse(rawMeta);

    // Dynamic width & pill bar count scaled by actual recording duration.
    final clampedSecs = meta.durationSeconds.clamp(1, 30);
    final bubbleWidth =
        (178.0 + (clampedSecs / 30.0) * 82.0).clamp(182.0, 260.0);
    final barCount = (13 + (clampedSecs / 30.0) * 10).round().clamp(13, 23);
    final bars = meta.peaks != null
        ? _resampleBars(meta.peaks!, barCount)
        : _fallbackBars(barCount);

    final baseInk =
        foregroundColor ?? (isMe ? surface.outgoingText : surface.incomingText);
    final hasScrubProgress = isPlaying || progress > 0.001;
    final activeBarColor = isMe ? Colors.white : accentColor;
    final idleBarColor = isMe
        ? Colors.white.withValues(alpha: 0.90)
        : baseInk.withValues(alpha: 0.74);
    final dimBarColor = baseInk.withValues(alpha: isMe ? 0.38 : 0.28);

    final playBg = isMe ? Colors.white : accentColor;
    final playFg = isMe
        ? accentColor
        : (accentColor.computeLuminance() > 0.42
            ? TalkuColors.pineCharcoal
            : Colors.white);

    return SizedBox(
      width: bubbleWidth,
      child: Row(
        children: [
          InkWell(
            onTap: onTogglePlay,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: playBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: playFg,
                size: 19,
              ),
            ),
          ),
          const SizedBox(width: 11),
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
                    height: 24,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        for (var i = 0; i < bars.length; i++)
                          Container(
                            width: 3.6,
                            height: (6 + bars[i] * 17).clamp(6.0, 23.0),
                            decoration: BoxDecoration(
                              color: !hasScrubProgress
                                  ? idleBarColor
                                  : ((i / bars.length) <= progress
                                      ? activeBarColor
                                      : dimBarColor),
                              borderRadius: BorderRadius.circular(2.5),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 11),
          Text(
            meta.durationLabel,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: baseInk.withValues(alpha: 0.94),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
