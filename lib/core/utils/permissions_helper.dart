import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Cross-platform helper for Microphone, Camera, and Notification permissions.
class PermissionsSnapshot {
  const PermissionsSnapshot({
    required this.microphone,
    required this.camera,
    required this.notifications,
  });

  final PermissionStatus microphone;
  final PermissionStatus camera;
  final PermissionStatus notifications;

  static String labelFor(PermissionStatus status) {
    if (status.isGranted || status.isLimited) return 'Allowed';
    if (status.isPermanentlyDenied) return 'Settings';
    return 'Enable';
  }
}

abstract final class PermissionsHelper {
  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<PermissionsSnapshot> checkAll() async {
    if (!_isMobile) {
      return const PermissionsSnapshot(
        microphone: PermissionStatus.granted,
        camera: PermissionStatus.granted,
        notifications: PermissionStatus.granted,
      );
    }
    final mic = await Permission.microphone.status;
    final cam = await Permission.camera.status;
    final notif = await Permission.notification.status;
    return PermissionsSnapshot(
      microphone: mic,
      camera: cam,
      notifications: notif,
    );
  }

  static Future<PermissionStatus> requestOrOpenSettings(
    Permission permission,
  ) async {
    if (!_isMobile) return PermissionStatus.granted;
    final current = await permission.status;
    if (current.isPermanentlyDenied) {
      await openAppSettings();
      return permission.status;
    }
    return permission.request();
  }
}
