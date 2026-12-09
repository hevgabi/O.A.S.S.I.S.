import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/knowledge_entry.dart';

/// An official file an Admin uploaded. [status] is processing, ready or failed.
/// It is read in [totalParts] parts (null until counted).
typedef KnowledgeDocument = ({
  String id,
  String fileName,
  String status,
  int entryCount,
  String? error,
  DateTime uploadedAt,
  int partsDone,
  int? totalParts,
});

/// [message] is shown to the Admin.
class ImageUploadException implements Exception {
  const ImageUploadException(this.message);

  final String message;
}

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
            entry.status == KnowledgeEntryStatus.published &&
            entry.enabled &&
            !entry.isExpired,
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
    String? imageId,
  }) async {
    final client = _client;
    if (client != null) {
      final row = await client
          .from('knowledge_entries')
          .insert({
            'title': title.trim(),
            'content': content.trim(),
            'publication_status': _statusToValue(status),
            ..._details(category, office, validUntil, imageId),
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
      imageId: imageId,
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
    String? imageId,
  }) async {
    final client = _client;
    if (client != null) {
      final row = await client
          .from('knowledge_entries')
          .update({
            'title': title.trim(),
            'content': content.trim(),
            'publication_status': _statusToValue(status),
            ..._details(category, office, validUntil, imageId),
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
      imageId: imageId,
      enabled: current.enabled,
      sourceDocumentId: current.sourceDocumentId,
    );
    _entries[index] = updated;
    return updated;
  }

  /// Turns one entry on or off for OASSIS. Its status stays as it is.
  Future<void> setEnabled(String id, bool enabled) async {
    final client = _client;
    if (client != null) {
      await client
          .from('knowledge_entries')
          .update({'is_enabled': enabled})
          .eq('entry_id', id);
      return;
    }
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index == -1) throw StateError('Knowledge entry no longer exists.');
    _entries[index] = _entries[index].copyWith(enabled: enabled);
  }

  /// Turns every entry made from an official file on or off.
  Future<void> setDocumentEnabled(String documentId, bool enabled) async {
    final client = _client;
    if (client != null) {
      await client
          .from('knowledge_entries')
          .update({'is_enabled': enabled})
          .eq('source_document_id', documentId);
      return;
    }
    for (var i = 0; i < _entries.length; i++) {
      if (_entries[i].sourceDocumentId == documentId) {
        _entries[i] = _entries[i].copyWith(enabled: enabled);
      }
    }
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

  static const _maxImageBytes = 1024 * 1024;

  /// Shrinks a photo to WebP (short side 1080 px at most), stores it, and
  /// returns its id for an entry's imageId. Throws [ImageUploadException].
  Future<String> uploadImage(Uint8List photo) async {
    final Uint8List image;
    try {
      image = await shrinkImage(photo);
    } catch (_) {
      throw const ImageUploadException('This image could not be opened.');
    }
    if (image.length > _maxImageBytes) {
      throw const ImageUploadException('This image is too detailed. Crop it.');
    }
    final client = _client;
    if (client == null) {
      throw const ImageUploadException('Images need the live app.');
    }
    try {
      final response = await client.functions.invoke(
        'entry-image',
        body: image,
      );
      return (response.data as Map)['image_id'] as String;
    } on FunctionException catch (error) {
      throw ImageUploadException(switch (error.status) {
        507 =>
          'Image storage is full (9 GB). Remove images from old entries, '
              'then try again.',
        503 => 'Image storage is not set up yet.',
        _ => 'Could not upload the image. Try again.',
      });
    } catch (_) {
      throw const ImageUploadException(
        'Could not upload the image. Try again.',
      );
    }
  }

  /// WebP (JPEG where the browser cannot make WebP) with the short side at most
  /// [side] pixels.
  static Future<Uint8List> shrinkImage(
    Uint8List photo, {
    int side = 1080,
  }) async {
    Future<Uint8List> encode(CompressFormat format, int quality) =>
        FlutterImageCompress.compressWithList(
          photo,
          minWidth: side,
          minHeight: side,
          quality: quality,
          format: format,
        );
    var format = CompressFormat.webp;
    var image = await encode(format, 80);
    // Safari cannot encode WebP and returns PNG instead.
    if (image.length < 4 || String.fromCharCodes(image.take(4)) != 'RIFF') {
      format = CompressFormat.jpeg;
      image = await encode(format, 80);
    }
    if (image.length > _maxImageBytes) image = await encode(format, 50);
    return image;
  }

  final List<KnowledgeDocument> _documents = [];

  Future<List<KnowledgeDocument>> getDocuments() async {
    final client = _client;
    if (client == null) return List.unmodifiable(_documents);
    final rows = await client
        .from('knowledge_documents')
        .select()
        .order('uploaded_at', ascending: false);
    return [
      for (final row in rows)
        (
          id: row['document_id'] as String,
          fileName: row['file_name'] as String,
          status: row['status'] as String,
          entryCount: row['entry_count'] as int,
          error: row['error_message'] as String?,
          uploadedAt: DateTime.parse(row['uploaded_at'] as String),
          partsDone: row['parts_done'] as int,
          totalParts: row['total_parts'] as int?,
        ),
    ];
  }

  /// Uploads the file to the private knowledge-files bucket, then asks the
  /// ingest-document Edge Function to read it once and save draft entries.
  /// Returns while the file is still being read.
  Future<void> uploadDocument(String fileName, Uint8List bytes) async {
    final client = _client;
    if (client == null) {
      _documents.insert(0, (
        id: 'doc-${_documents.length + 1}',
        fileName: fileName,
        status: 'ready',
        entryCount: 0,
        error: null,
        uploadedAt: DateTime.now().toUtc(),
        partsDone: 1,
        totalParts: 1,
      ));
      return;
    }
    final safeName = fileName.replaceAll(RegExp(r'[^\w.\-]+'), '_');
    final path = '${DateTime.now().microsecondsSinceEpoch}/$safeName';
    await client.storage.from('knowledge-files').uploadBinary(path, bytes);
    await client.functions.invoke(
      'ingest-document',
      body: {'file_name': fileName, 'storage_path': path},
    );
  }

  /// Reads a failed file again from the part where it stopped.
  Future<void> retryDocument(String id) async {
    final client = _client;
    if (client == null) {
      final i = _documents.indexWhere((d) => d.id == id);
      if (i < 0) return;
      final d = _documents[i];
      _documents[i] = (
        id: d.id,
        fileName: d.fileName,
        status: 'ready',
        entryCount: d.entryCount,
        error: null,
        uploadedAt: d.uploadedAt,
        partsDone: d.partsDone,
        totalParts: d.totalParts,
      );
      return;
    }
    await client.functions.invoke(
      'ingest-document',
      body: {'retry_document_id': id},
    );
  }

  /// Deletes the file record, every entry made from it, and the stored file.
  Future<void> deleteDocument(String id) async {
    final client = _client;
    if (client == null) {
      _documents.removeWhere((d) => d.id == id);
      return;
    }
    final row = await client
        .from('knowledge_documents')
        .delete()
        .eq('document_id', id)
        .select('storage_path')
        .single();
    await client.storage.from('knowledge-files').remove([
      row['storage_path'] as String,
    ]);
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
    enabled: row['is_enabled'] as bool? ?? true,
    sourceDocumentId: row['source_document_id'] as String?,
    imageId: row['image_id'] as String?,
  );

  static String? _clean(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, Object?> _details(
    KnowledgeCategory category,
    String? office,
    DateTime? validUntil,
    String? imageId,
  ) => {
    'image_id': imageId,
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
