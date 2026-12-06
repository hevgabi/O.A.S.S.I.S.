import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/interaction_log.dart';
import '../models/unanswered_inquiry.dart';
import 'auth_service.dart';

typedef StudentAccount = ({
  String email,
  String status,
  DateTime? activatedAt,
  DateTime? codeExpiresAt,
});

typedef ActivationCode = ({String email, String code, DateTime expiresAt});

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

  final List<InteractionLog> _interactionLogs = [
    InteractionLog(
      id: 'log-001',
      question: 'What documents do I need to enroll?',
      sourceType: InquirySourceType.student,
      recordedAt: DateTime.utc(2026, 10, 25, 8, 42),
    ),
    InteractionLog(
      id: 'log-002',
      question: 'Where is the Student Affairs Office?',
      sourceType: InquirySourceType.visitor,
      recordedAt: DateTime.utc(2026, 10, 24, 16, 18),
    ),
    InteractionLog(
      id: 'log-003',
      question: 'What time does the Registrar open?',
      sourceType: InquirySourceType.student,
      recordedAt: DateTime.utc(2026, 10, 24, 7, 55),
    ),
  ];

  final List<StudentAccount> _students = [
    (
      email: 'provisioned@mail.com',
      status: 'provisioned',
      activatedAt: null,
      codeExpiresAt: null,
    ),
    (
      email: 'student@mail.com',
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

  Future<List<InteractionLog>> getInteractionLogs() async {
    final client = _client;
    if (client == null) return List.unmodifiable(_interactionLogs);
    final rows = await client.rpc('admin_get_interaction_logs') as List;
    return [
      for (final row in rows.cast<Map>())
        InteractionLog(
          id: row['log_id'] as String,
          question: row['question_text'] as String,
          recordedAt: DateTime.parse(row['recorded_at'] as String),
          sourceType: _source(row['source']),
          studentIdentity: row['student_email'] as String?,
        ),
    ];
  }

  /// Provisions the Student if the email is new and returns a one-time code.
  /// The code is not stored in plain text, so it can only be shown now.
  Future<ActivationCode> issueActivationCode(String email) async {
    final client = _client;
    if (client == null) return _issueDemoCode(email);
    final rows =
        await client.rpc(
              'admin_issue_activation_code',
              params: {'p_email': email},
            )
            as List;
    final row = rows.cast<Map>().single;
    return (
      email: row['email'] as String,
      code: row['code'] as String,
      expiresAt: DateTime.parse(row['expires_at'] as String),
    );
  }

  Future<List<StudentAccount>> getStudents() async {
    final client = _client;
    if (client == null) return List.unmodifiable(_students);
    final rows = await client.rpc('admin_list_students') as List;
    return [
      for (final row in rows.cast<Map>())
        (
          email: row['email'] as String,
          status: row['account_status'] as String,
          activatedAt: _date(row['activated_at']),
          codeExpiresAt: _date(row['code_expires_at']),
        ),
    ];
  }

  ActivationCode _issueDemoCode(String rawEmail) {
    final email = rawEmail.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      throw const PostgrestException(
        message: 'invalid_input: enter a valid email',
        code: '22023',
      );
    }
    final index = _students.indexWhere((s) => s.email == email);
    if (index >= 0 && _students[index].status != 'provisioned') {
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
    final expiresAt = DateTime.now().add(const Duration(days: 7));
    final student = (
      email: email,
      status: 'provisioned',
      activatedAt: null,
      codeExpiresAt: expiresAt,
    );
    if (index >= 0) {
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
