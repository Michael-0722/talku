import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Plays subtle tactile chat sound effects (typing tick, send pop, receive chime)
/// using tiny bundled WAV assets so playback is instant and works offline.
class ChatSoundService {
  AudioPlayer? _typingPlayer;
  AudioPlayer? _sendPlayer;
  AudioPlayer? _receivePlayer;
  AudioPlayer? _seenPlayer;
  DateTime _lastTypingAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastSeenAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  Future<AudioPlayer> _ensureLoaded(
    AudioPlayer? existing,
    String assetPath,
    double volume,
  ) async {
    if (existing != null) return existing;
    final player = AudioPlayer();
    await player.setVolume(volume);
    await player.setAsset(assetPath);
    return player;
  }

  /// Soft throttled tactile tick when the user types a character.
  Future<void> playTyping() async {
    if (_disposed) return;
    final now = DateTime.now();
    if (now.difference(_lastTypingAt).inMilliseconds < 48) return;
    _lastTypingAt = now;
    try {
      final player = _typingPlayer = await _ensureLoaded(
        _typingPlayer,
        'assets/audio/typing.wav',
        0.22,
      );
      if (_disposed) return;
      await player.seek(Duration.zero);
      await player.play();
    } catch (e) {
      debugPrint('Talku typing sound skipped: $e');
    }
  }

  /// Crisp upward pop when sending a message.
  Future<void> playSend() async {
    if (_disposed) return;
    try {
      final player = _sendPlayer = await _ensureLoaded(
        _sendPlayer,
        'assets/audio/send.wav',
        0.48,
      );
      if (_disposed) return;
      await player.seek(Duration.zero);
      await player.play();
    } catch (e) {
      debugPrint('Talku send sound skipped: $e');
    }
  }

  /// Warm double-tone chime when receiving a message.
  Future<void> playReceive() async {
    if (_disposed) return;
    try {
      final player = _receivePlayer = await _ensureLoaded(
        _receivePlayer,
        'assets/audio/receive.wav',
        0.52,
      );
      if (_disposed) return;
      await player.seek(Duration.zero);
      await player.play();
    } catch (e) {
      debugPrint('Talku receive sound skipped: $e');
    }
  }

  /// Soft ping when an outgoing message is marked as read (throttled so a
  /// batch of read receipts only plays once).
  Future<void> playSeen() async {
    if (_disposed) return;
    final now = DateTime.now();
    if (now.difference(_lastSeenAt).inMilliseconds < 350) return;
    _lastSeenAt = now;
    try {
      final player = _seenPlayer = await _ensureLoaded(
        _seenPlayer,
        'assets/audio/seen.wav',
        0.30,
      );
      if (_disposed) return;
      await player.seek(Duration.zero);
      await player.play();
    } catch (e) {
      debugPrint('Talku seen sound skipped: $e');
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    final players = [_typingPlayer, _sendPlayer, _receivePlayer, _seenPlayer];
    _typingPlayer = null;
    _sendPlayer = null;
    _receivePlayer = null;
    _seenPlayer = null;
    for (final p in players) {
      if (p == null) continue;
      try {
        await p.dispose();
      } catch (_) {}
    }
  }
}
