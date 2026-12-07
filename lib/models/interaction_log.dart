import 'unanswered_inquiry.dart';

/// One topic a Student asked about, or one question that has no topic yet.
/// Visitor questions are always single.
class InteractionLog {
  const InteractionLog({
    required this.id,
    required this.title,
    required this.startedAt,
    required this.endedAt,
    required this.sourceType,
    this.summary = '',
    this.keywords = const [],
    this.studentId,
    this.studentEmail,
    this.questionCount = 1,
    this.unansweredCount = 0,
  });

  final String id;
  final String title;
  final String summary;
  final List<String> keywords;
  final DateTime startedAt;
  final DateTime endedAt;
  final InquirySourceType sourceType;

  /// Null for Visitors, and for Students without a saved ID.
  final String? studentId;
  final String? studentEmail;
  final int questionCount;
  final int unansweredCount;

  String get who => switch (sourceType) {
    InquirySourceType.student => [
      studentId,
      studentEmail,
    ].nonNulls.join(' · ').ifEmpty('Student'),
    InquirySourceType.visitor => 'Visitor · anonymous',
    InquirySourceType.unknown => 'Source unavailable',
  };
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// A question inside a log. [answer] is null when the reply was not kept.
typedef LogItem = ({
  String question,
  String? answer,
  bool? answered,
  DateTime recordedAt,
});
