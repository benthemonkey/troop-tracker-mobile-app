import 'package:flutter_test/flutter_test.dart';
import 'package:tt_mobile_app/models/troop_to_confirm.dart';

void main() {
  test('TroopToConfirm.fromJson reads a troop', () {
    final subject = TroopToConfirm.fromJson({
      'id': 12,
      'event_name': 'Holiday Parade',
      'shift_time': 'Sat, Dec 5 · 9:00 AM – 1:00 PM',
      'url': '/events/details/4#shift-9',
    });

    expect(subject.id, 12);
    expect(subject.eventName, 'Holiday Parade');
    expect(subject.shiftTime, 'Sat, Dec 5 · 9:00 AM – 1:00 PM');
    expect(subject.url, '/events/details/4#shift-9');
  });

  test('AttendanceAnswer.fromJson reads a recorded answer', () {
    final subject = AttendanceAnswer.fromJson({
      'outcome': 'recorded',
      'message': 'Your dedication has been logged.',
      'url': null,
    });

    expect(subject.message, 'Your dedication has been logged.');
    expect(subject.clubChoiceUrl, isNull);
  });

  test('AttendanceAnswer.fromJson reads the club choice page', () {
    final subject = AttendanceAnswer.fromJson({
      'outcome': 'choose_club',
      'message': '',
      'url': '/events/complete/12/abc',
    });

    expect(subject.message, '');
    expect(subject.clubChoiceUrl, '/events/complete/12/abc');
  });

  test('AttendanceAnswer.fromJson treats a missing message as empty', () {
    expect(AttendanceAnswer.fromJson({'outcome': 'recorded'}).message, '');
  });
}
