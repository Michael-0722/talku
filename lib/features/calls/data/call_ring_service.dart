import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Plays looping outbound ringback and inbound ringtone audio using bundled WAV
/// assets so ringing works offline on iOS, Android, and Web without extra deps.
class CallRingService {
  AudioPlayer? _player;
  bool _disposed = false;

  Future<void> _playAsset(String assetPath, {required double volume}) async {
    if (_disposed) return;
    try {
      await stop();
      final player = _player ??= AudioPlayer();
      await player.setLoopMode(LoopMode.one);
      await player.setVolume(volume);
      await player.setAsset(assetPath);
      if (!_disposed) {
        await player.play();
      }
    } catch (e) {
      debugPrint('Talku CallRingService skipped ($assetPath): $e');
    }
  }

  /// Plays the soft calling ringback tone while waiting for the callee to answer.
  Future<void> startRingback() =>
      _playAsset('assets/audio/ringback.wav', volume: 0.55);

  /// Plays the gentle chime ringtone for an incoming call dialog.
  Future<void> startRingtone() =>
      _playAsset('assets/audio/ringtone.wav', volume: 0.78);

  /// Stops and disposes the underlying player immediately so native mobile
  /// audio focus is released back to WebRTC voice chat (preventing muted mic).
  Future<void> stop() async {
    final player = _player;
    _player = null;
    if (player == null) return;
    try {
      if (player.playing) {
        await player.stop();
      }
      await player.dispose();
    } catch (_) {}
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
  }
}
