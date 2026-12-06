import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/knowledge_entry.dart';

/// Admin knowledge-base CRUD. The in-memory store is retained only for widget
/// tests and runs where Supabase has not been configured.
class KnowledgeBaseService {
  KnowledgeBaseService._() : _entries = _sampleEntries();

  KnowledgeBaseService.forTesting({
    List<KnowledgeEntry> initialEntries = const [],
  }) : _entries = List.of(initialEntries);

  static final KnowledgeBaseService instance = KnowledgeBaseService._();

  final List<KnowledgeEntry> _entries;
  SupabaseClient? _client;

  void configure(SupabaseClient client) => _client = client;

  static List<KnowledgeEntry> _sampleEntries() => [
    KnowledgeEntry(
      id: 'kb-enrollment',
      title: 'Enrollment requirements',
      content:
          'Prepare your completed enrollment form, latest report card, and '
          'proof of identity. Confirm the current requirements with the '
          'Registrar before your visit.',
      status: KnowledgeEntryStatus.draft,
      createdAt: DateTime.utc(2026, 10, 20, 8),
      updatedAt: DateTime.utc(2026, 10, 25, 9, 15),
    ),
    KnowledgeEntry(
      id: 'kb-directions',
      title: 'Campus directions',
      content:
          'The Student Affairs Office is in the main administration building. '
          'Ask the campus guard for directions when you arrive.',
      status: KnowledgeEntryStatus.published,
      createdAt: DateTime.utc(2026, 10, 18, 8),
      updatedAt: DateTime.utc(2026, 10, 24, 14, 30),
    ),
  ];

  Future<List<KnowledgeEntry>> getEntries() async {
    final client = _client;
    if (client != null) {
      final rows = await client
          .from('knowledge_entries')
          .select()
          .order('updated_at', ascending: false)
          .order('entry_id');
      return rows
          .map((row) => _entryFromRow(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    }
    final entries = List<KnowledgeEntry>.of(_entries)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List.unmodifiable(entries);
  }

  /// Retrieval callers must use this published-only view.
  Future<List<KnowledgeEntry>> getPublishedEntries() async {
    final client = _client;
    if (client != null) {
      final rows = List<dynamic>.from(
        await client.rpc('get_published_knowledge') as List,
      );
      return rows
          .map(
            (row) => _entryFromRow({
              ...Map<String, dynamic>.from(row as Map),
              'publication_status': 'published',
              'created_at': Map<String, dynamic>.from(row)['updated_at'],
            }),
          )
          .toList(growable: false);
    }
    return List.unmodifiable(
      _entries.where(
        (entry) =>
            entry.status == KnowledgeEntryStatus.published && !entry.isExpired,
      ),
    );
  }

  Future<KnowledgeEntry> addEntry({
    required String title,
    required String content,
    KnowledgeEntryStatus status = KnowledgeEntryStatus.draft,
    KnowledgeCategory category = KnowledgeCategory.general,
    String? office,
    DateTime? validUntil,
  }) async {
    final client = _client;
    if (client != null) {
      final row = await client
          .from('knowledge_entries')
          .insert({
            'title': title.trim(),
            'content': content.trim(),
            'publication_status': _statusToValue(status),
            ..._details(category, office, validUntil),
          })
          .select()
          .single();
      return _entryFromRow(row);
    }
    final now = DateTime.now().toUtc();
    final entry = KnowledgeEntry(
      id: 'kb-${now.microsecondsSinceEpoch}',
      title: title,
      content: content,
      status: status,
      createdAt: now,
      updatedAt: now,
      category: category,
      office: _clean(office),
      validUntil: validUntil,
    );
    _entries.insert(0, entry);
    return entry;
  }

  Future<KnowledgeEntry> updateEntry(
    String id, {
    required String title,
    required String content,
    required KnowledgeEntryStatus status,
    KnowledgeCategory category = KnowledgeCategory.general,
    String? office,
    DateTime? validUntil,
  }) async {
    final client = _client;
    if (client != null) {
      final row = await client
          .from('knowledge_entries')
          .update({
            'title': title.trim(),
            'content': content.trim(),
            'publication_status': _statusToValue(status),
            ..._details(category, office, validUntil),
          })
          .eq('entry_id', id)
          .select()
          .single();
      return _entryFromRow(row);
    }
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index == -1) throw StateError('Knowledge entry no longer exists.');

    final current = _entries[index];
    final updated = KnowledgeEntry(
      id: id,
      title: title,
      content: content,
      status: status,
      createdAt: current.createdAt,
      updatedAt: DateTime.now().toUtc(),
      category: category,
      office: _clean(office),
      validUntil: validUntil,
    );
    _entries[index] = updated;
    return updated;
  }

  Future<void> deleteEntry(String id) async {
    final client = _client;
    if (client != null) {
      await client.from('knowledge_entries').delete().eq('entry_id', id);
      return;
    }
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index == -1) throw StateError('Knowledge entry no longer exists.');
    _entries.removeAt(index);
  }

  KnowledgeEntry _entryFromRow(Map<String, dynamic> row) => KnowledgeEntry(
    id: row['entry_id'] as String,
    title: row['title'] as String,
    content: row['content'] as String,
    status: _statusFromValue(row['publication_status'] as String),
    createdAt: DateTime.parse(row['created_at'] as String),
    updatedAt: DateTime.parse(row['updated_at'] as String),
    category: KnowledgeCategory.fromValue(row['category'] as String?),
    office: row['office'] as String?,
    validUntil: row['valid_until'] == null
        ? null
        : DateTime.parse(row['valid_until'] as String),
  );

  static String? _clean(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, Object?> _details(
    KnowledgeCategory category,
    String? office,
    DateTime? validUntil,
  ) => {
    'category': category.value,
    'office': _clean(office),
    'valid_until': validUntil == null
        ? null
        : '${validUntil.year.toString().padLeft(4, '0')}-'
              '${validUntil.month.toString().padLeft(2, '0')}-'
              '${validUntil.day.toString().padLeft(2, '0')}',
  };

  KnowledgeEntryStatus _statusFromValue(String value) => switch (value) {
    'published' => KnowledgeEntryStatus.published,
    'pending_approval' => KnowledgeEntryStatus.pendingApproval,
    _ => KnowledgeEntryStatus.draft,
  };

  String _statusToValue(KnowledgeEntryStatus status) => switch (status) {
    KnowledgeEntryStatus.draft => 'draft',
    KnowledgeEntryStatus.pendingApproval => 'pending_approval',
    KnowledgeEntryStatus.published => 'published',
  };
}
