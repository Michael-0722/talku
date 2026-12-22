import 'dart:js_interop';

@JS('Notification')
extension type _JSNotification._(JSObject _) implements JSObject {
  external static String get permission;
  external static JSPromise<JSString> requestPermission();
  external factory _JSNotification(
    String title,
    _JSNotificationOptions options,
  );
}

@JS()
extension type _JSNotificationOptions._(JSObject _) implements JSObject {
  external factory _JSNotificationOptions({
    String? body,
    String? tag,
    String? icon,
  });
}

Future<void> requestWebNotificationPermission() async {
  try {
    if (_JSNotification.permission == 'default') {
      await _JSNotification.requestPermission().toDart;
    }
  } catch (_) {
    // Browser may block or not support Notification API.
  }
}

void showWebNotification({
  required String title,
  required String body,
  String? tag,
}) {
  try {
    if (_JSNotification.permission != 'granted') return;
    _JSNotification(
      title,
      _JSNotificationOptions(
        body: body,
        tag: tag,
        icon: 'icons/Icon-192.png',
      ),
    );
  } catch (_) {
    // Ignore unsupported browser notification errors.
  }
}
