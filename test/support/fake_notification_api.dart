import 'dart:async';

import 'package:tt_mobile_app/models/push_notification.dart';
import 'package:tt_mobile_app/models/troop_to_confirm.dart';
import 'package:tt_mobile_app/services/notification_api_service.dart';

/// An inbox held in memory instead of on the tracker.
class FakeNotificationApi implements NotificationApiService {
  FakeNotificationApi([List<PushNotification>? inbox]) : inbox = inbox ?? [];

  List<PushNotification> inbox;
  final List<String> markedRead = [];
  int fetches = 0;
  int cleared = 0;

  /// The troops waiting for "did you make it?"; null acts like a tracker
  /// that doesn't list them.
  List<TroopToConfirm>? troopsToConfirm = [];

  /// What confirmAttendance() returns. Null acts like a failed request.
  AttendanceAnswer? answer = const AttendanceAnswer(message: 'Recorded');

  /// Each answer sent, as (troop id, attended).
  final List<(int, bool)> answers = [];

  /// When set, fetchAll() waits for it, so a test can look mid-load.
  Completer<void>? fetchGate;

  /// When set, confirmAttendance() waits for it, so a test can look mid-send.
  Completer<void>? answerGate;

  @override
  Future<List<PushNotification>> fetchAll() async {
    fetches++;
    await fetchGate?.future;
    return List.of(inbox);
  }

  @override
  Future<void> markRead(String id) async => markedRead.add(id);

  @override
  Future<void> clearAll() async {
    cleared++;
    inbox = [];
  }

  @override
  Future<List<TroopToConfirm>?> fetchTroopsToConfirm() async {
    final troops = troopsToConfirm;
    return troops == null ? null : List.of(troops);
  }

  @override
  Future<AttendanceAnswer?> confirmAttendance(int troopId, {required bool attended}) async {
    answers.add((troopId, attended));
    await answerGate?.future;
    return answer;
  }
}
