import 'package:flutter_test/flutter_test.dart';
import 'package:tt_mobile_app/services/geolocation_service.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../support/test_env.dart';

void main() {
  late int asked;
  late bool granted;
  Object? permissionError;
  late GeolocationService subject;

  setUp(() {
    loadTestEnv();
    asked = 0;
    granted = true;
    permissionError = null;
    subject = GeolocationService(
      requestLocation: () async {
        asked++;
        if (permissionError != null) throw permissionError!;
        return granted;
      },
    );
  });

  Future<GeolocationPermissionsResponse> prompt(String origin) =>
      subject.onShowPrompt(GeolocationPermissionsRequestParams(origin: origin));

  test('gives the tracker the location once the member allows it, and remembers it', () async {
    final response = await prompt('https://tracker.example.org');

    expect(asked, 1);
    expect(response.allow, isTrue);
    expect(response.retain, isTrue);
  });

  test('refuses the tracker when the member says no, and asks again next time', () async {
    granted = false;

    final response = await prompt('https://tracker.example.org');

    expect(response.allow, isFalse);
    expect(response.retain, isFalse);
  });

  test('never gives the location to another site, and never asks the member for one', () async {
    final response = await prompt('https://evil.example.com');

    expect(asked, 0);
    expect(response.allow, isFalse);
  });

  test('refuses when the permission request fails', () async {
    permissionError = Exception('no activity');

    final response = await prompt('https://tracker.example.org');

    expect(response.allow, isFalse);
  });
}
