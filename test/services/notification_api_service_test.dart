import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tt_mobile_app/services/notification_api_service.dart';
import 'package:tt_mobile_app/services/push_notification_service.dart';

import '../support/test_env.dart';

void main() {
  late List<http.Request> requests;

  NotificationApiService subjectReturning(http.Response response, {String? token = 'tok'}) {
    return NotificationApiService(
      client: MockClient((request) async {
        requests.add(request);
        return response;
      }),
      token: () => token,
    );
  }

  setUp(() {
    loadTestEnv();
    requests = [];
    PushNotificationService.reset();
  });

  group('fetchAll', () {
    test('returns the notifications and sends the device token', () async {
      final subject = subjectReturning(
        http.Response(
          jsonEncode([
            {
              'id': '1',
              'title': 'Hello',
              'body': 'World',
              'url': '/events/1',
              'read_at': null,
              'created_at': '2026-11-01T10:00:00Z',
            },
          ]),
          200,
        ),
      );

      final result = await subject.fetchAll();

      expect(result.single.id, '1');
      expect(requests.single.method, 'GET');
      expect(requests.single.url.toString(), 'https://tracker.example.org/api/push-notifications');
      expect(requests.single.headers['FCM-Token'], 'tok');
      expect(requests.single.headers['Accept'], 'application/json');
    });

    test('returns nothing when the device is not registered', () async {
      final subject = subjectReturning(http.Response('Unauthorized', 401));

      expect(await subject.fetchAll(), isEmpty);
    });

    test('returns nothing when the response is not JSON', () async {
      final subject = subjectReturning(http.Response('<html>', 200));

      expect(await subject.fetchAll(), isEmpty);
    });

    test('sends an empty token before the device has one', () async {
      final subject = subjectReturning(http.Response('[]', 200), token: null);

      await subject.fetchAll();

      expect(requests.single.headers['FCM-Token'], '');
    });
  });

  test('markRead posts to the notification', () async {
    final subject = subjectReturning(http.Response('', 204));

    await subject.markRead('abc');

    expect(requests.single.method, 'POST');
    expect(
      requests.single.url.toString(),
      'https://tracker.example.org/api/push-notifications/abc/read',
    );
  });

  test('clearAll deletes the inbox', () async {
    final subject = subjectReturning(http.Response('', 204));

    await subject.clearAll();

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.toString(), 'https://tracker.example.org/api/push-notifications');
  });

  group('fetchTroopsToConfirm', () {
    test('returns the troops and sends the device token', () async {
      final subject = subjectReturning(
        http.Response(
          jsonEncode([
            {
              'id': 12,
              'event_name': 'Holiday Parade',
              'shift_time': '9:00 AM - 1:00 PM',
              'url': '/events/details/4#shift-9',
            },
          ]),
          200,
        ),
      );

      final result = await subject.fetchTroopsToConfirm();

      expect(result!.single.id, 12);
      expect(requests.single.method, 'GET');
      expect(
        requests.single.url.toString(),
        'https://tracker.example.org/api/push-notifications/troops-to-confirm',
      );
      expect(requests.single.headers['FCM-Token'], 'tok');
    });

    test('returns null from a tracker that does not list them', () async {
      final subject = subjectReturning(http.Response('Not Found', 404));

      expect(await subject.fetchTroopsToConfirm(), isNull);
    });

    test('returns null when the response is not JSON', () async {
      final subject = subjectReturning(http.Response('<html>', 200));

      expect(await subject.fetchTroopsToConfirm(), isNull);
    });
  });

  group('confirmAttendance', () {
    test('posts Made It and returns the tracker\'s message', () async {
      final subject = subjectReturning(
        http.Response(jsonEncode({'outcome': 'recorded', 'message': 'Logged', 'url': null}), 200),
      );

      final answer = await subject.confirmAttendance(12, attended: true);

      expect(answer!.message, 'Logged');
      expect(answer.clubChoiceUrl, isNull);
      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.toString(),
        'https://tracker.example.org/api/push-notifications/troops-to-confirm/12',
      );
      expect(requests.single.headers['FCM-Token'], 'tok');
      expect(requests.single.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(requests.single.body), {'status': 'attended'});
    });

    test('posts Missed It', () async {
      final subject = subjectReturning(
        http.Response(jsonEncode({'outcome': 'recorded', 'message': 'Noted', 'url': null}), 200),
      );

      await subject.confirmAttendance(12, attended: false);

      expect(jsonDecode(requests.single.body), {'status': 'unabletoattend'});
    });

    test('returns the club choice page', () async {
      final subject = subjectReturning(
        http.Response(
          jsonEncode({'outcome': 'choose_club', 'message': '', 'url': '/events/complete/12/x'}),
          200,
        ),
      );

      final answer = await subject.confirmAttendance(12, attended: true);

      expect(answer!.clubChoiceUrl, '/events/complete/12/x');
    });

    test('a troop that can no longer be answered says so', () async {
      for (final status in [403, 404]) {
        final subject = subjectReturning(http.Response('', status));

        final answer = await subject.confirmAttendance(12, attended: true);

        expect(answer!.message, NotificationApiService.alreadyClosedMessage);
        expect(answer.clubChoiceUrl, isNull);
      }
    });

    test('returns null when the device is not registered', () async {
      final subject = subjectReturning(http.Response('', 401));

      expect(await subject.confirmAttendance(12, attended: true), isNull);
    });
  });

  test('network errors are swallowed', () async {
    final subject = NotificationApiService(
      client: MockClient((_) async => throw http.ClientException('offline')),
      token: () => 'tok',
    );

    expect(await subject.fetchAll(), isEmpty);
    await subject.markRead('abc');
    await subject.clearAll();
    expect(await subject.fetchTroopsToConfirm(), isNull);
    expect(await subject.confirmAttendance(12, attended: true), isNull);
  });

  test('uses the FCM token from PushNotificationService by default', () async {
    PushNotificationService.currentToken = 'device-token';
    final subject = NotificationApiService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('[]', 200);
      }),
    );

    await subject.fetchAll();

    expect(requests.single.headers['FCM-Token'], 'device-token');
  });

  test('builds its own HTTP client by default', () {
    expect(NotificationApiService(), isA<NotificationApiService>());
  });
}
