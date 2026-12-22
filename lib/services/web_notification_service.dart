import 'package:flutter/foundation.dart';
import 'package:talku/services/web_notification_service_stub.dart'
    if (dart.library.js_interop) 'package:talku/services/web_notification_service_web.dart';

/// Cross-platform browser notification helper (safe no-op on mobile/desktop).
abstract final class WebNotificationService {
  static Future<void> requestPermission() async {
    if (!kIsWeb) return;
    await requestWebNotificationPermission();
  }

  static void show({
    required String title,
    required String body,
    String? tag,
  }) {
    if (!kIsWeb) return;
    showWebNotification(title: title, body: body, tag: tag);
  }
}
