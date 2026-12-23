import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'permission_service.dart';
import 'webview_service.dart';

/// Answers a web page's request for the device's location on Android.
///
/// The Android WebView refuses `navigator.geolocation` unless the app answers its prompt, so
/// "From where I am" on the events list never found the member. Only the tracker's own pages get
/// the location, and only once the member allows it in the system prompt.
/// iOS needs none of this: WKWebView asks the member itself, using the app's location permission.
class GeolocationService {
  GeolocationService({Future<bool> Function()? requestLocation})
      : _requestLocation = requestLocation ?? PermissionService.requestLocation;

  final Future<bool> Function() _requestLocation;

  /// Allows the page's origin when it is the tracker and the member grants the location. An
  /// allowed origin is remembered, so the page can tell on its next load that it may ask.
  Future<GeolocationPermissionsResponse> onShowPrompt(
    GeolocationPermissionsRequestParams request,
  ) async {
    var allow = false;
    if (WebViewService.isInternalUrl(request.origin)) {
      try {
        allow = await _requestLocation();
      } catch (_) {
        allow = false;
      }
    }
    return GeolocationPermissionsResponse(allow: allow, retain: allow);
  }
}
