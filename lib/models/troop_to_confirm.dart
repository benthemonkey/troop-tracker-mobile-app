/// A troop still waiting for the trooper's "did you make it?" answer, as the
/// tracker's `/api/push-notifications/troops-to-confirm` endpoint returns it.
class TroopToConfirm {
  final int id;
  final String eventName;
  final String shiftTime;
  final String url;

  const TroopToConfirm({
    required this.id,
    required this.eventName,
    required this.shiftTime,
    required this.url,
  });

  factory TroopToConfirm.fromJson(Map<String, dynamic> json) {
    return TroopToConfirm(
      id: json['id'] as int,
      eventName: json['event_name'] as String,
      shiftTime: json['shift_time'] as String,
      url: json['url'] as String,
    );
  }
}

/// What the tracker did with a "Made It" or "Missed It" answer.
class AttendanceAnswer {
  /// The line to show the trooper. Empty when [clubChoiceUrl] is set.
  final String message;

  /// Set when the costume can credit more than one club: the page where the
  /// trooper picks which, before the answer is recorded.
  final String? clubChoiceUrl;

  const AttendanceAnswer({required this.message, this.clubChoiceUrl});

  factory AttendanceAnswer.fromJson(Map<String, dynamic> json) {
    return AttendanceAnswer(
      message: json['message'] as String? ?? '',
      clubChoiceUrl: json['url'] as String?,
    );
  }
}
