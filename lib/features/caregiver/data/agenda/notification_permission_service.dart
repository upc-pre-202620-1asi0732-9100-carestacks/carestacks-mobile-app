import 'package:permission_handler/permission_handler.dart';

enum NotificationPermissionState { active, disabled, unknown }

class NotificationPermissionService {
  const NotificationPermissionService({
    Future<PermissionStatus> Function()? checkStatus,
    Future<PermissionStatus> Function()? requestPermission,
  }) : _checkStatus = checkStatus ?? _readNotificationPermission,
       _requestPermission = requestPermission ?? _requestNotificationPermission;

  final Future<PermissionStatus> Function() _checkStatus;
  final Future<PermissionStatus> Function() _requestPermission;

  Future<NotificationPermissionState> status() async {
    try {
      return _mapStatus(await _checkStatus());
    } catch (_) {
      return NotificationPermissionState.unknown;
    }
  }

  Future<NotificationPermissionState> request() async {
    try {
      return _mapStatus(await _requestPermission());
    } catch (_) {
      return NotificationPermissionState.unknown;
    }
  }

  static NotificationPermissionState _mapStatus(PermissionStatus status) =>
      switch (status) {
        PermissionStatus.granted ||
        PermissionStatus.provisional => NotificationPermissionState.active,
        PermissionStatus.denied ||
        PermissionStatus.permanentlyDenied ||
        PermissionStatus.restricted => NotificationPermissionState.disabled,
        PermissionStatus.limited => NotificationPermissionState.unknown,
      };

  static Future<PermissionStatus> _readNotificationPermission() =>
      Permission.notification.status;

  static Future<PermissionStatus> _requestNotificationPermission() =>
      Permission.notification.request();
}
