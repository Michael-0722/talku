import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:talku/services/web_pip_service_stub.dart'
    if (dart.library.js_interop) 'package:talku/services/web_pip_service_web.dart';

/// Unified OS-level Picture-in-Picture service:
/// - Android: auto-enters System PiP when pressing Home during a video call
///   and supports manual pop-out via `MethodChannel('talku/pip')`.
/// - Web: pops the active WebRTC `<video>` into native browser PiP so it floats
///   over other browser tabs and desktop apps.
abstract final class SystemPipService {
  static const MethodChannel _channel = MethodChannel('talku/pip');
  static bool _initialized = false;

  /// True while the Android Activity is currently shrunk inside System PiP.
  static final ValueNotifier<bool> isInSystemPip = ValueNotifier<bool>(false);

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get canPopOut => kIsWeb ? isWebPipSupported() : _isAndroid;

  static void ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    if (_isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onPipChanged') {
          isInSystemPip.value = call.arguments == true;
        }
      });
    }
  }

  /// Tells Android whether pressing Home should automatically float Talku into
  /// System Picture-in-Picture.
  static Future<void> setCallActive({
    required bool active,
    required bool isVideo,
  }) async {
    ensureInitialized();
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setCallActive', {
        'active': active,
        'isVideo': isVideo,
      });
    } catch (_) {}
  }

  /// Manually pops the active video call out into OS-level PiP (Android or Web).
  static Future<bool> enterPopOutPip() async {
    ensureInitialized();
    if (kIsWeb) {
      return toggleWebVideoPip();
    }
    if (_isAndroid) {
      try {
        return (await _channel.invokeMethod<bool>('enterPip')) ?? false;
      } catch (_) {
        return false;
      }
    }
    return false;
  }
}
