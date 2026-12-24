import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The WebView only gets the device's location if the manifest declares it, which unit tests
// can't otherwise reach.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('declares approximate and precise location for Near me', () {
    expect(manifest, contains('android.permission.ACCESS_COARSE_LOCATION'));
    expect(manifest, contains('android.permission.ACCESS_FINE_LOCATION'));
  });

  test('asks for no background location', () {
    expect(manifest, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
  });
}
