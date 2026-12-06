import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/interaction_log.dart';
import '../models/unanswered_inquiry.dart';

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

  static InquirySourceType _source(Object? value) => switch (value) {
    'student' => InquirySourceType.student,
    'visitor' => InquirySourceType.visitor,
    _ => InquirySourceType.unknown,
  };
}
