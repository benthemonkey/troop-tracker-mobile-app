import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'url_launcher_service.dart';
import 'webview_service.dart';

/// Saves the files a tracker page downloads: "Add to calendar" (.ics), CSV exports,
/// attachments, and files a page makes itself, such as the Wrapped video.
///
/// Android's WebView does nothing with a download unless the app takes it, and webview_flutter's
/// own download listener hands the URL to the navigation delegate. For a tracker URL that loads
/// the download again, which starts it again, in a loop; a `blob:` URL goes to the browser,
/// which can't open it. So `MainActivity` replaces that listener (see [attach]) and sends each
/// download to [start]:
///
/// * A tracker URL goes to Android's download manager with the WebView's cookies. The file lands
///   in Downloads with the usual notification, and tapping that opens it (a calendar for .ics).
/// * A `blob:` URL of a tracker page is read by the page itself, which posts the file to
///   [pageChannel] ([receive]). A `data:` URL is decoded here. Either is saved to Downloads, or,
///   before Android 10, offered through the share sheet.
/// * Any other URL opens in the browser, like any other link to another site.
///
/// iOS isn't affected: WKWebView doesn't hand downloads to the app this way.
class DownloadService {
  DownloadService({
    MethodChannel? channel,
    Future<void> Function(ShareParams params)? share,
    Future<bool> Function(String url)? openExternal,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _share = share ?? _systemShare,
        _openExternal = openExternal ?? UrlLauncherService.openExternal;

  /// The method channel to `MainActivity`.
  static const String channelName = 'troop_tracker/downloads';

  /// The JavaScript channel the app's own read script posts a `blob:` download's file to.
  static const String pageChannel = 'TroopTrackerDownload';

  static const int maxBytes = 50 * 1024 * 1024;

  static const Map<String, String> _extensions = {
    'text/calendar': 'ics',
    'text/csv': 'csv',
    'text/plain': 'txt',
    'application/pdf': 'pdf',
    'image/png': 'png',
    'image/jpeg': 'jpg',
    'image/gif': 'gif',
    'video/mp4': 'mp4',
    'video/webm': 'webm',
  };

  final MethodChannel _channel;
  final Future<void> Function(ShareParams params) _share;
  final Future<bool> Function(String url) _openExternal;
  Future<void> Function(String javaScript)? _runJavaScript;

  /// `blob:` downloads waiting for the page to post their file, so a page can't save files the
  /// person didn't download.
  final Set<String> _pending = {};

  /// Takes over the downloads of the WebView behind [platform], on Android only. Call it after
  /// the navigation delegate is set: setting one puts webview_flutter's listener back.
  Future<void> attach(
    Object platform, {
    required Future<void> Function(String javaScript) runJavaScript,
  }) async {
    if (platform is! AndroidWebViewController) return;
    await connect(platform.webViewIdentifier, runJavaScript: runJavaScript);
  }

  /// Asks `MainActivity` to send the downloads of the WebView [webViewId] to [start];
  /// [runJavaScript] runs a script in its page.
  Future<void> connect(
    int webViewId, {
    required Future<void> Function(String javaScript) runJavaScript,
  }) async {
    _runJavaScript = runJavaScript;
    _channel.setMethodCallHandler(_onNativeCall);
    if (await _invoke('attach', {'webViewId': webViewId}) != true) {
      debugPrint('[Download] no WebView $webViewId to take downloads from');
    }
  }

  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method != 'onDownloadStart') return;
    final args = Map<String, Object?>.from(call.arguments as Map);
    await start(
      url: args['url'] as String? ?? '',
      contentDisposition: args['contentDisposition'] as String? ?? '',
      mimeType: args['mimeType'] as String? ?? '',
      userAgent: args['userAgent'] as String? ?? '',
    );
  }

  /// Handles a download the WebView started.
  Future<void> start({
    required String url,
    String contentDisposition = '',
    String mimeType = '',
    String userAgent = '',
  }) async {
    final type = _baseType(mimeType);
    final filename = fileName(url, contentDisposition: contentDisposition, mimeType: type);

    if (url.startsWith('data:')) {
      final file = _decode(url, filename);
      if (file != null) await _save(file);
      return;
    }
    if (url.startsWith('blob:')) {
      final runJavaScript = _runJavaScript;
      if (runJavaScript == null || !WebViewService.isInternalUrl(url.substring(5))) return;
      _pending.add(url);
      try {
        await runJavaScript(_readScript(url, filename));
      } catch (e) {
        _pending.remove(url);
        debugPrint('[Download] read script failed: $e');
      }
      return;
    }
    if (WebViewService.isInternalUrl(url)) {
      await _invoke('enqueue', {
        'url': url,
        'filename': filename,
        'mimeType': type,
        'userAgent': userAgent,
      });
      return;
    }
    if (url.startsWith('https://') || url.startsWith('http://')) await _openExternal(url);
  }

  /// Saves the file a tracker page posted for a pending `blob:` download. Returns false, saving
  /// nothing, for anything else.
  Future<bool> receive(String message) async {
    Object? json;
    try {
      json = jsonDecode(message);
    } on FormatException {
      return false;
    }
    if (json is! Map<String, dynamic>) return false;
    final url = json['url'];
    if (url is! String || !_pending.remove(url)) return false;

    final data = json['data'];
    if (data is! String) {
      debugPrint('[Download] the page could not read $url: ${json['error']}');
      return false;
    }
    final name = json['filename'];
    final file = _decode(data, name is String ? name : '');
    if (file == null) return false;
    await _save(file);
    return true;
  }

  /// A plain file name for a download, from its Content-Disposition, else its URL, with an
  /// extension that matches [mimeType] when it has none.
  static String fileName(String url, {String contentDisposition = '', String mimeType = ''}) {
    String? name;
    final encoded = RegExp(r"filename\*\s*=\s*[\w-]+''([^;]+)", caseSensitive: false)
        .firstMatch(contentDisposition);
    if (encoded != null) {
      try {
        name = Uri.decodeComponent(encoded.group(1)!.trim());
      } on ArgumentError {
        name = null;
      }
    }
    name ??= RegExp(r'filename\s*=\s*"?([^";]+)"?', caseSensitive: false)
        .firstMatch(contentDisposition)
        ?.group(1);
    if (name == null && (url.startsWith('https://') || url.startsWith('http://'))) {
      final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
      final last = segments.isEmpty ? '' : segments.last;
      if (last.contains('.')) name = last;
    }
    return _clean(name ?? '', _baseType(mimeType));
  }

  static String _clean(String name, String type) {
    final dot = name.lastIndexOf('.');
    final hasExtension = dot > 0 && RegExp(r'^[A-Za-z0-9]{1,8}$').hasMatch(name.substring(dot + 1));
    final extension =
        hasExtension ? name.substring(dot + 1).toLowerCase() : (_extensions[type] ?? '');
    final base = (hasExtension ? name.substring(0, dot) : name)
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final short = base.length > 60 ? base.substring(0, 60) : base;
    final stem = short.isEmpty ? 'troop-tracker' : short;
    return extension.isEmpty ? stem : '$stem.$extension';
  }

  static String _baseType(String mimeType) => mimeType.split(';').first.trim().toLowerCase();

  static _DownloadedFile? _decode(String dataUrl, String name) {
    final match = RegExp(r'^data:([^;,]*)((?:;[^;,]*)*),(.*)$', dotAll: true).firstMatch(dataUrl);
    if (match == null) return null;
    final type = _baseType(match.group(1)!.isEmpty ? 'text/plain' : match.group(1)!);
    final payload = match.group(3)!;
    final isBase64 = match.group(2)!.split(';').contains('base64');
    if ((isBase64 ? payload.length * 3 ~/ 4 : payload.length) > maxBytes) return null;
    try {
      final bytes = isBase64
          ? base64Decode(payload)
          : Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
      return _DownloadedFile(bytes: bytes, name: _clean(name, type), type: type);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _save(_DownloadedFile file) async {
    final saved = await _invoke('save', {
      'bytes': file.bytes,
      'filename': file.name,
      'mimeType': file.type,
    });
    if (saved == true) return;
    // Android 9 and earlier: Downloads needs a storage permission the app doesn't ask for.
    try {
      await _share(
        ShareParams(
          files: [XFile.fromData(file.bytes, mimeType: file.type, name: file.name)],
          fileNameOverrides: [file.name],
        ),
      );
    } catch (e) {
      debugPrint('[Download] share failed: $e');
    }
  }

  Future<Object?> _invoke(String method, Map<String, Object?> arguments) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } catch (e) {
      debugPrint('[Download] $method failed: $e');
      return null;
    }
  }

  /// Reads a `blob:` URL in the page that made it (only that page can) and posts the file, under
  /// the name of the link's download attribute, to [pageChannel].
  static String _readScript(String url, String filename) => '''
(async function () {
  var url = ${jsonEncode(url)};
  var name = ${jsonEncode(filename)};
  var links = document.querySelectorAll('a[download]');
  for (var i = 0; i < links.length; i++) {
    if (links[i].href === url && links[i].getAttribute('download')) {
      name = links[i].getAttribute('download');
    }
  }
  try {
    var blob = await (await fetch(url)).blob();
    var reader = new FileReader();
    reader.onload = function () {
      $pageChannel.postMessage(JSON.stringify({ url: url, filename: name, data: reader.result }));
    };
    reader.readAsDataURL(blob);
  } catch (e) {
    $pageChannel.postMessage(JSON.stringify({ url: url, error: String(e) }));
  }
})();''';

  static Future<void> _systemShare(ShareParams params) => SharePlus.instance.share(params);
}

class _DownloadedFile {
  const _DownloadedFile({required this.bytes, required this.name, required this.type});

  final Uint8List bytes;
  final String name;
  final String type;
}
