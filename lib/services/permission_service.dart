import 'package:permission_handler/permission_handler.dart';

/// Handles runtime permission requests: the camera and photo library for uploads from the
/// WebView, and the device's location for a tracker page that asks where the member is.
abstract final class PermissionService {
  /// Requests camera permission. Returns true if granted.
  static Future<bool> requestCamera() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  /// Requests photo library access. Returns true if granted.
  /// On Android 13+ this maps to READ_MEDIA_IMAGES; on older versions,
  /// READ_EXTERNAL_STORAGE. permission_handler handles the difference.
  static Future<bool> requestPhotos() async {
    final status = await Permission.photos.request();
    return status.isGranted;
  }

  /// Requests the device's location while the app is open. Returns true if granted, precise or
  /// approximate.
  static Future<bool> requestLocation() async {
    final status = await Permission.locationWhenInUse.request();
    return status.isGranted;
  }

  /// Opens the OS app settings screen so the user can manually grant
  /// a permission that was previously denied.
  static Future<void> openSettings() => openAppSettings();
}
