import 'dart:math';

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/admin_summary.dart';
import '../models/interaction_log.dart';
import '../models/knowledge_entry.dart';
import '../models/unanswered_inquiry.dart';
import 'auth_service.dart';

/// What the Admin can do about a failed action. Never shows the raw error.
String adminErrorHint(Object error) => switch (error) {
  PostgrestException(code: '42501' || 'PGRST301' || 'PGRST303') =>
    'Your session no longer has access. Sign in again.',
  PostgrestException(code: 'P0002' || 'PGRST116') ||
  StateError() => 'It may have been removed already. Reload the list.',
  PostgrestException(code: '22023' || '23514') =>
    'Check the details, then try again.',
  PostgrestException() => 'Try again in a moment.',
  _ => 'Check your connection, then try again.',
};

typedef StudentAccount = ({
  String email,
  String? studentId,
  String status,
  DateTime? activatedAt,
  DateTime? codeExpiresAt,
});

typedef ActivationCode = ({String email, String code, DateTime expiresAt});

typedef StudentRow = ({String studentId, String email});

/// What an import does, or did, with one row. The statuses are listed in
/// migration 20. [code] is set only after an import.
typedef StudentCheck = ({
  String studentId,
  String email,
  String status,
  String? note,
  String? code,
  DateTime? expiresAt,
});

/// Campus information that several unanswered questions ask for. It has no
/// answer; the Admin writes one.
typedef TopicSuggestion = ({
  String id,
  String title,
  List<({String id, String question})> questions,
});

/// Admin review lists from the admin_get_* RPCs, plus resolving inquiries. The sample lists
/// are used only in tests and runs without Supabase.
class AdminService {
  AdminService._();

  static final AdminService instance = AdminService._();

  final List<UnansweredInquiry> _unansweredInquiries = [
    UnansweredInquiry(
      id: 'inq-001',
      question: 'Can I enroll if my Form 137 is still being processed?',
      sourceType: InquirySourceType.student,
      recordedAt: DateTime.utc(2026, 10, 25, 9, 15),
    ),
    UnansweredInquiry(
      id: 'inq-002',
      question: 'Where can parents request a certificate of enrollment?',
      sourceType: InquirySourceType.visitor,
      recordedAt: DateTime.utc(2026, 10, 24, 14, 30),
    ),
    UnansweredInquiry(
      id: 'inq-003',
      question: 'Is the library open during the Saturday review session?',
      sourceType: InquirySourceType.student,
      recordedAt: DateTime.utc(2026, 10, 23, 11, 5),
    ),
  ];

  final List<TopicSuggestion> _topics = [
    (
      id: 'topic-001',
      title: 'School uniform rules',
      questions: [
        (id: 'inq-101', question: 'Can I wear PE uniform on Fridays?'),
        (id: 'inq-102', question: 'Pwede ba civilian pag walang uniform?'),
      ],
    ),
  ];

  final List<(InteractionLog, List<LogItem>)> _logs = [
    (
      InteractionLog(
        id: 'log-001',
        title: 'Enrollment requirements',
        summary:
            'The Student asked which documents are needed to enroll and if '
            'Form 137 can follow. OASSIS could not answer the second question.',
        keywords: const ['enrollment', 'documents', 'form 137'],
        sourceType: InquirySourceType.student,
        studentId: '02000123456',
        studentEmail: 'student@mail.com',
        startedAt: DateTime.utc(2026, 10, 25, 8, 42),
        endedAt: DateTime.utc(2026, 10, 25, 8, 47),
        questionCount: 2,
        unansweredCount: 1,
      ),
      [
        (
          question: 'What documents do I need to enroll?',
          answer: 'Bring your report card and birth certificate.',
          answered: true,
          recordedAt: DateTime.utc(2026, 10, 25, 8, 42),
        ),
        (
          question: 'Can I enroll if my Form 137 is still being processed?',
          answer: null,
          answered: false,
          recordedAt: DateTime.utc(2026, 10, 25, 8, 47),
        ),
      ],
    ),
    (
      InteractionLog(
        id: 'log-002',
        title: 'Where is the Student Affairs Office?',
        sourceType: InquirySourceType.visitor,
        startedAt: DateTime.utc(2026, 10, 24, 16, 18),
        endedAt: DateTime.utc(2026, 10, 24, 16, 18),
      ),
      [
        (
          question: 'Where is the Student Affairs Office?',
          answer: null,
          answered: true,
          recordedAt: DateTime.utc(2026, 10, 24, 16, 18),
        ),
      ],
    ),
  ];

  final List<StudentAccount> _students = [
    (
      email: 'provisioned@mail.com',
      studentId: null,
      status: 'provisioned',
      activatedAt: null,
      codeExpiresAt: null,
    ),
    (
      email: 'student@mail.com',
      studentId: null,
      status: 'active',
      activatedAt: DateTime.utc(2026, 10, 20, 8),
      codeExpiresAt: null,
    ),
  ];

  SupabaseClient? _client;

  void configure(SupabaseClient client) => _client = client;

  Future<List<UnansweredInquiry>> getUnansweredInquiries() async {
    final client = _client;
    if (client == null) return List.unmodifiable(_unansweredInquiries);
    final rows = await client.rpc('admin_get_unanswered_inquiries') as List;
    return [
      for (final row in rows.cast<Map>())
        UnansweredInquiry(
          id: row['inquiry_id'] as String,
          question: row['inquiry_text'] as String,
          recordedAt: DateTime.parse(row['recorded_at'] as String),
          sourceType: _source(row['source']),
        ),
    ];
  }

  /// Marks an inquiry handled so it leaves the open list. [entryId] links the
  /// knowledge entry that now answers it.
  Future<void> resolveInquiry(String inquiryId, {String? entryId}) async {
    final client = _client;
    if (client == null) {
      _unansweredInquiries.removeWhere((inquiry) => inquiry.id == inquiryId);
      return;
    }
    await client.rpc(
      'admin_resolve_inquiry',
      params: {'p_inquiry_id': inquiryId, 'p_entry_id': entryId},
    );
  }

  /// Totals for the Summary screen.
  Future<AdminSummaryData> getSummary(SummaryRange range) async {
    final client = _client;
    if (client == null) {
      return const AdminSummaryData(
        campusQuestions: 3,
        unansweredQuestions: 1,
        helpfulRatings: 1,
        notHelpfulRatings: 0,
        topics: [AdminSummaryTopic(title: 'Enrollment', count: 1)],
        notHelpfulAnswers: [],
      );
    }
    final data =
        await client.rpc('admin_get_summary', params: {'p_days': range.days})
            as Map;
    return AdminSummaryData(
      campusQuestions: data['total_questions'] as int,
      unansweredQuestions: data['unanswered_questions'] as int,
      helpfulRatings: data['helpful_count'] as int,
      notHelpfulRatings: data['not_helpful_count'] as int,
      topics: [
        for (final t in (data['top_topics'] as List).cast<Map>())
          AdminSummaryTopic(
            title: KnowledgeCategory.fromValue(t['category'] as String?).label,
            count: t['count'] as int,
          ),
      ],
      notHelpfulAnswers: [
        for (final a in (data['not_helpful_answers'] as List).cast<Map>())
          AdminSummaryFeedback(
            question: a['question_text'] as String,
            answer: a['answer_text'] as String?,
          ),
      ],
    );
  }

  /// Open suggested topics, the most asked first.
  Future<List<TopicSuggestion>> getTopics() async {
    final client = _client;
    if (client == null) return List.unmodifiable(_topics);
    final rows = await client.rpc('admin_get_topic_suggestions') as List;
    return [
      for (final row in rows.cast<Map>())
        (
          id: row['suggestion_id'] as String,
          title: row['title'] as String,
          questions: [
            for (final q in (row['questions'] as List).cast<Map>())
              (
                id: q['inquiry_id'] as String,
                question: q['question'] as String,
              ),
          ],
        ),
    ];
  }

  /// Groups new unanswered questions into topics. Returns how many topics are
  /// new or have more questions.
  Future<int> buildTopics() async {
    final client = _client;
    if (client == null) return 0;
    final response = await client.functions.invoke(
      'build-logs',
      body: {'topics': true},
    );
    return (response.data as Map)['topics'] as int;
  }

  /// Closes a topic and its questions. [entryId] is the knowledge entry that
  /// now answers it; without one the topic is dismissed.
  Future<void> resolveTopic(String topicId, {String? entryId}) async {
    final client = _client;
    if (client == null) {
      _topics.removeWhere((topic) => topic.id == topicId);
      return;
    }
    await client.rpc(
      'admin_resolve_topic',
      params: {'p_suggestion_id': topicId, 'p_entry_id': entryId},
    );
  }

  static const logPageSize = 30;

  /// One page of logs, newest first. [search] looks in the questions, topic,
  /// keywords, student ID and email. [after] is the last log already shown.
  Future<List<InteractionLog>> searchLogs({
    String search = '',
    InquirySourceType? source,
    bool unanswered = false,
    DateTimeRange? dates,
    InteractionLog? after,
  }) async {
    final from = dates?.start;
    final end = dates?.end;
    // The last day counts in full.
    final to = end == null ? null : DateTime(end.year, end.month, end.day + 1);
    final client = _client;
    if (client == null) {
      final text = search.trim().toLowerCase();
      return [
        for (final (log, items) in _logs)
          if ([
                log.title,
                log.summary,
                ...log.keywords,
                ?log.studentId,
                ?log.studentEmail,
                for (final item in items) item.question,
              ].any((value) => value.toLowerCase().contains(text)) &&
              (source == null || log.sourceType == source) &&
              (!unanswered || log.unansweredCount > 0) &&
              (from == null || !log.endedAt.isBefore(from)) &&
              (to == null || log.startedAt.isBefore(to)) &&
              after == null)
            log,
      ];
    }
    final rows =
        await client.rpc(
              'admin_search_logs',
              params: {
                'p_search': search,
                'p_source': source?.name,
                'p_unanswered': unanswered,
                'p_from': from?.toUtc().toIso8601String(),
                'p_to': to?.toUtc().toIso8601String(),
                'p_limit': logPageSize,
                'p_before': after?.endedAt.toUtc().toIso8601String(),
                'p_before_id': after?.id,
              },
            )
            as List;
    return [
      for (final row in rows.cast<Map>())
        InteractionLog(
          id: row['id'] as String,
          title: row['title'] as String,
          summary: row['summary'] as String? ?? '',
          keywords: (row['keywords'] as List).cast<String>(),
          startedAt: DateTime.parse(row['started_at'] as String),
          endedAt: DateTime.parse(row['ended_at'] as String),
          sourceType: _source(row['source']),
          studentId: row['student_id'] as String?,
          studentEmail: row['student_email'] as String?,
          questionCount: row['question_count'] as int,
          unansweredCount: row['unanswered_count'] as int,
        ),
    ];
  }

  /// The questions and answers inside a log, oldest first.
  Future<List<LogItem>> getLogItems(String logId) async {
    final client = _client;
    if (client == null) {
      return _logs.firstWhere((entry) => entry.$1.id == logId).$2;
    }
    final rows =
        await client.rpc('admin_get_log_items', params: {'p_id': logId})
            as List;
    return [
      for (final row in rows.cast<Map>())
        (
          question: row['question_text'] as String,
          answer: row['answer_text'] as String?,
          answered: row['answered'] as bool?,
          recordedAt: DateTime.parse(row['recorded_at'] as String),
        ),
    ];
  }

  /// Groups the questions of quiet conversations into logs. Returns how many
  /// logs are new or updated.
  Future<int> buildLogs() async {
    final client = _client;
    if (client == null) return 0;
    final response = await client.functions.invoke('build-logs');
    return (response.data as Map)['built'] as int;
  }

  /// Provisions the Student if the email is new and returns a one-time code.
  /// The code is not stored in plain text, so it can only be shown now.
  /// With [reset] it is for an active Student who forgot the password.
  Future<ActivationCode> issueActivationCode(
    String email, {
    bool reset = false,
  }) async {
    final client = _client;
    if (client == null) return _issueDemoCode(email, reset);
    final rows =
        await client.rpc(
              'admin_issue_activation_code',
              params: {'p_email': email, 'p_reset': reset},
            )
            as List;
    final row = rows.cast<Map>().single;
    return (
      email: row['email'] as String,
      code: row['code'] as String,
      expiresAt: DateTime.parse(row['expires_at'] as String),
    );
  }

  /// Checks a list against the accounts without changing anything.
  Future<List<StudentCheck>> checkStudents(List<StudentRow> students) =>
      _sendStudents('admin_check_students', students);

  /// Adds up to 50 Students, saves their IDs and returns their one-time codes.
  Future<List<StudentCheck>> importStudents(List<StudentRow> students) =>
      _sendStudents('admin_import_students', students);

  Future<List<StudentCheck>> _sendStudents(
    String function,
    List<StudentRow> students,
  ) async {
    final client = _client;
    if (client == null) {
      return [
        for (final student in students)
          _demoStudent(student, save: function == 'admin_import_students'),
      ];
    }
    final rows =
        await client.rpc(
              function,
              params: {
                'p_rows': [
                  for (final s in students)
                    {'student_id': s.studentId, 'email': s.email},
                ],
              },
            )
            as List;
    return [
      for (final row in rows.cast<Map>())
        (
          studentId: row['student_id'] as String,
          email: row['email'] as String,
          status: row['status'] as String,
          note: row['note'] as String?,
          code: row['code'] as String?,
          expiresAt: _date(row['expires_at']),
        ),
    ];
  }

  static const studentListLimit = 100;

  /// The first [studentListLimit] Students whose email or ID contains [search].
  Future<List<StudentAccount>> getStudents({String search = ''}) async {
    final client = _client;
    if (client == null) {
      final text = search.trim().toLowerCase();
      return [
        for (final s in _students)
          if (s.email.contains(text) ||
              (s.studentId ?? '').toLowerCase().contains(text))
            s,
      ];
    }
    final rows =
        await client.rpc(
              'admin_list_students',
              params: {'p_search': search, 'p_limit': studentListLimit},
            )
            as List;
    return [
      for (final row in rows.cast<Map>())
        (
          email: row['email'] as String,
          studentId: row['student_id'] as String?,
          status: row['account_status'] as String,
          activatedAt: _date(row['activated_at']),
          codeExpiresAt: _date(row['code_expires_at']),
        ),
    ];
  }

  // ponytail: the demo knows only the main cases; the database has all of them.
  StudentCheck _demoStudent(StudentRow row, {required bool save}) {
    final email = row.email.trim().toLowerCase();
    final studentId = row.studentId.trim().toUpperCase();
    var index = _students.indexWhere((s) => s.email == email);
    final existing = index < 0 ? null : _students[index];
    final problem = !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
        ? 'Email is not valid'
        : studentId.isEmpty
        ? 'Student ID is missing'
        : null;
    final status = problem != null
        ? 'error'
        : existing == null
        ? 'new'
        : existing.status != 'active'
        ? 'no_code'
        : existing.studentId == studentId
        ? 'active'
        : 'update';
    ActivationCode? code;
    if (save && (status == 'new' || status == 'no_code')) {
      code = _issueDemoCode(email, false);
      index = _students.indexWhere((s) => s.email == email);
    }
    if (save && index >= 0 && problem == null) {
      final s = _students[index];
      _students[index] = (
        email: s.email,
        studentId: studentId,
        status: s.status,
        activatedAt: s.activatedAt,
        codeExpiresAt: s.codeExpiresAt,
      );
    }
    return (
      studentId: studentId,
      email: email,
      status: status,
      note: problem,
      code: code?.code,
      expiresAt: code?.expiresAt,
    );
  }

  ActivationCode _issueDemoCode(String rawEmail, bool reset) {
    final email = rawEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      throw const PostgrestException(
        message: 'invalid_input: enter a valid email',
        code: '22023',
      );
    }
    final index = _students.indexWhere((s) => s.email == email);
    if (!reset && index >= 0 && _students[index].status != 'provisioned') {
      throw const PostgrestException(
        message:
            'invalid_input: this account is already active or is not a Student',
        code: '22023',
      );
    }
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final raw = List.generate(
      8,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    final expiresAt = DateTime.now().add(Duration(days: reset ? 1 : 7));
    final student = (
      email: email,
      studentId: index < 0 ? null : _students[index].studentId,
      status: 'provisioned',
      activatedAt: null,
      codeExpiresAt: expiresAt,
    );
    if (reset) {
      // The account stays active; only the code is new.
    } else if (index >= 0) {
      _students[index] = student;
    } else {
      _students.insert(0, student);
    }
    DemoAuthBackend.issuedCodes[email] = raw;
    return (
      email: email,
      code: '${raw.substring(0, 4)}-${raw.substring(4)}',
      expiresAt: expiresAt,
    );
  }

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  static InquirySourceType _source(Object? value) => switch (value) {
    'student' => InquirySourceType.student,
    'visitor' => InquirySourceType.visitor,
    _ => InquirySourceType.unknown,
  };
}
