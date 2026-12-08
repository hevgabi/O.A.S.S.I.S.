/// [days] includes today. Null means all time.
enum SummaryRange {
  last7Days(7),
  last30Days(30),
  allTime(null);

  const SummaryRange(this.days);

  final int? days;
}

class AdminSummaryTopic {
  const AdminSummaryTopic({required this.title, required this.count});

  final String title;
  final int count;
}

class AdminSummaryFeedback {
  const AdminSummaryFeedback({required this.question, required this.answer});

  final String question;

  /// Null when the logs did not keep the answer.
  final String? answer;
}

class AdminSummaryData {
  const AdminSummaryData({
    required this.campusQuestions,
    required this.unansweredQuestions,
    required this.helpfulRatings,
    required this.notHelpfulRatings,
    required this.topics,
    required this.notHelpfulAnswers,
  });

  final int campusQuestions;
  final int unansweredQuestions;
  final int helpfulRatings;
  final int notHelpfulRatings;
  final List<AdminSummaryTopic> topics;
  final List<AdminSummaryFeedback> notHelpfulAnswers;

  bool get isEmpty =>
      campusQuestions == 0 &&
      unansweredQuestions == 0 &&
      helpfulRatings == 0 &&
      notHelpfulRatings == 0 &&
      topics.isEmpty &&
      notHelpfulAnswers.isEmpty;
}
