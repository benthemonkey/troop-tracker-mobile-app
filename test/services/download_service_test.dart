import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tt_mobile_app/services/download_service.dart';

import '../support/test_env.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(DownloadService.channelName);
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> native;
  late Object? saveResult;
  late List<ShareParams> shared;
  late List<String> opened;
  late List<String> scripts;
  late DownloadService subject;

  /// Plays MainActivity reporting a download the WebView started.
  Future<void> downloadStarts(Map<String, String> args) async {
    await messenger.handlePlatformMessage(
      DownloadService.channelName,
      const StandardMethodCodec().encodeMethodCall(MethodCall('onDownloadStart', args)),
      (_) {},
    );
  }

  List<MethodCall> calls(String method) => native.where((c) => c.method == method).toList();

  setUp(() async {
    loadTestEnv(internalDomains: 'forum.example.net');
    native = [];
    saveResult = true;
    shared = [];
    opened = [];
    scripts = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call);
      return switch (call.method) {
        'save' => saveResult,
        _ => true,
      };
    });
    subject = DownloadService(
      share: (params) async => shared.add(params),
      openExternal: (url) async {
        opened.add(url);
        return true;
      },
    );
    await subject.connect(7, runJavaScript: (script) async => scripts.add(script));
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('connect', () {
    test('asks MainActivity for the WebView\'s downloads', () {
      expect(calls('attach').single.arguments, {'webViewId': 7});
    });

    test('leaves a WebView that isn\'t Android\'s alone', () async {
      native.clear();
      await DownloadService().attach(Object(), runJavaScript: (_) async {});
      expect(native, isEmpty);
    });
  });

  group('a tracker download', () {
    test('goes to the download manager under its own name', () async {
      await downloadStarts({
        'url': 'https://tracker.example.org/events/details/42/calendar.ics',
        'contentDisposition': 'attachment; filename="holiday-parade.ics"',
        'mimeType': 'text/calendar; charset=utf-8',
        'userAgent': 'Mozilla/5.0',
      });

      expect(calls('enqueue').single.arguments, {
        'url': 'https://tracker.example.org/events/details/42/calendar.ics',
        'filename': 'holiday-parade.ics',
        'mimeType': 'text/calendar',
        'userAgent': 'Mozilla/5.0',
      });
      expect(opened, isEmpty);
    });

    test('from the forum goes to the download manager too', () async {
      await downloadStarts({'url': 'https://forum.example.net/attachments/costume.pdf'});

      expect((calls('enqueue').single.arguments as Map)['filename'], 'costume.pdf');
    });

    test('from another site opens in the browser instead', () async {
      await downloadStarts({'url': 'https://elsewhere.example.com/file.zip'});

      expect(calls('enqueue'), isEmpty);
      expect(opened, ['https://elsewhere.example.com/file.zip']);
    });
  });

  group('a file the page made (blob:)', () {
    const blob = 'blob:https://tracker.example.org/0b5c-41';

    Future<void> pageReadsIt() => downloadStarts({'url': blob, 'mimeType': 'video/mp4'});

    String posted({String url = blob, String filename = 'wrapped-2026.mp4'}) => jsonEncode({
          'url': url,
          'filename': filename,
          'data': 'data:video/mp4;base64,${base64Encode([1, 2, 3])}',
        });

    test('is read by the page, then saved to Downloads under the link\'s name', () async {
      await pageReadsIt();
      expect(scripts.single, contains(jsonEncode(blob)));
      expect(scripts.single, contains('${DownloadService.pageChannel}.postMessage'));

      expect(await subject.receive(posted()), isTrue);

      final save = calls('save').single.arguments as Map;
      expect(save['bytes'], Uint8List.fromList([1, 2, 3]));
      expect(save['filename'], 'wrapped-2026.mp4');
      expect(save['mimeType'], 'video/mp4');
      expect(shared, isEmpty);
    });

    test('is saved once, however often the page posts it', () async {
      await pageReadsIt();

      expect(await subject.receive(posted()), isTrue);
      expect(await subject.receive(posted()), isFalse);
      expect(calls('save'), hasLength(1));
    });

    test('a page can\'t save a file nobody downloaded', () async {
      expect(await subject.receive(posted()), isFalse);
      expect(calls('save'), isEmpty);
    });

    test('from another site\'s page isn\'t read', () async {
      await downloadStarts({'url': 'blob:https://elsewhere.example.com/0b5c-41'});

      expect(scripts, isEmpty);
    });

    test('a page that couldn\'t read it saves nothing', () async {
      await pageReadsIt();

      expect(await subject.receive(jsonEncode({'url': blob, 'error': 'TypeError'})), isFalse);
      expect(calls('save'), isEmpty);
    });

    test('before Android 10 goes to the share sheet instead', () async {
      saveResult = false;
      await pageReadsIt();

      await subject.receive(posted());

      final file = shared.single.files!.single;
      expect(await file.readAsBytes(), [1, 2, 3]);
      expect(shared.single.fileNameOverrides, ['wrapped-2026.mp4']);
    });
  });

  test('a data: download is saved straight away', () async {
    await downloadStarts({'url': 'data:text/csv,name%2Cid%0AAda%2C1'});

    final save = calls('save').single.arguments as Map;
    expect(utf8.decode(save['bytes'] as Uint8List), 'name,id\nAda,1');
    expect(save['filename'], 'troop-tracker.csv');
  });

  group('fileName', () {
    test('reads a quoted or an encoded Content-Disposition name', () {
      expect(
        DownloadService.fileName('https://x/a',
            contentDisposition: 'attachment; filename="a b.ics"'),
        'a-b.ics',
      );
      expect(
        DownloadService.fileName(
          'https://x/a',
          contentDisposition:
              "attachment; filename=\"plain.csv\"; filename*=UTF-8''Parade%20Roster.csv",
        ),
        'Parade-Roster.csv',
      );
    });

    test('falls back to the URL, then to the type', () {
      expect(DownloadService.fileName('https://x/events/calendar.ics?x=1'), 'calendar.ics');
      expect(
          DownloadService.fileName('https://x/export', mimeType: 'text/csv'), 'troop-tracker.csv');
      expect(DownloadService.fileName('blob:https://x/0b5c'), 'troop-tracker');
    });

    test('keeps a name from leaving Downloads or running long', () {
      expect(
        DownloadService.fileName('https://x/a',
            contentDisposition: 'filename="../../etc/passwd.txt"'),
        'etc-passwd.txt',
      );
      final long =
          DownloadService.fileName('https://x/a', contentDisposition: 'filename="${'a' * 90}.ics"');
      expect(long, '${'a' * 60}.ics');
    });
  });
}
