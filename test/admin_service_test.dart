import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/models/knowledge_entry.dart';
import 'package:oassis_app/services/knowledge_base_service.dart';

void main() {
  test('KnowledgeEntry CRUD timestamps and published-only retrieval', () async {
    final original = KnowledgeEntry(
      id: 'entry-1',
      title: 'Existing',
      content: 'Approved text',
      status: KnowledgeEntryStatus.published,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final service = KnowledgeBaseService.forTesting(initialEntries: [original]);

    expect((await service.getPublishedEntries()).map((entry) => entry.id), [
      'entry-1',
    ]);

    final created = await service.addEntry(title: 'New', content: 'Guidance');
    expect(created.status, KnowledgeEntryStatus.draft);
    expect(created.createdAt.isUtc, isTrue);
    expect(created.updatedAt, created.createdAt);
    expect((await service.getPublishedEntries()).map((entry) => entry.id), [
      'entry-1',
    ]);

    final updated = await service.updateEntry(
      'entry-1',
      title: 'Revised',
      content: 'Updated guidance',
      status: KnowledgeEntryStatus.pendingApproval,
    );
    expect(updated.title, 'Revised');
    expect(updated.createdAt, original.createdAt);
    expect(updated.updatedAt.isAfter(original.updatedAt), isTrue);
    expect(await service.getPublishedEntries(), isEmpty);

    await service.updateEntry(
      'entry-1',
      title: 'Revised',
      content: 'Updated guidance',
      status: KnowledgeEntryStatus.published,
    );
    expect((await service.getPublishedEntries()).single.id, 'entry-1');

    await service.deleteEntry('entry-1');
    expect(await service.getEntries(), hasLength(1));
  });

  test(
    'Entry details round-trip and expired entries are not retrievable',
    () async {
      final service = KnowledgeBaseService.forTesting();
      final entry = await service.addEntry(
        title: 'Exam week schedule',
        content: 'Exams run Monday to Friday.',
        status: KnowledgeEntryStatus.published,
        category: KnowledgeCategory.schedules,
        office: '  Registrar  ',
        validUntil: DateTime.now().subtract(const Duration(days: 1)),
      );
      expect(entry.category, KnowledgeCategory.schedules);
      expect(entry.office, 'Registrar');
      expect(entry.isExpired, isTrue);
      expect(await service.getPublishedEntries(), isEmpty);

      final renewed = await service.updateEntry(
        entry.id,
        title: entry.title,
        content: entry.content,
        status: KnowledgeEntryStatus.published,
        category: KnowledgeCategory.schedules,
      );
      expect(renewed.office, isNull);
      expect(renewed.validUntil, isNull);
      expect((await service.getPublishedEntries()).single.id, entry.id);
    },
  );

  test(
    'turned-off entries are not retrievable, per entry and per file',
    () async {
      KnowledgeEntry fromFile(String id) => KnowledgeEntry(
        id: id,
        title: id,
        content: 'Text',
        status: KnowledgeEntryStatus.published,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        sourceDocumentId: 'doc-1',
      );
      final service = KnowledgeBaseService.forTesting(
        initialEntries: [fromFile('a'), fromFile('b')],
      );

      await service.setEnabled('a', false);
      expect((await service.getPublishedEntries()).map((e) => e.id), ['b']);

      final edited = await service.updateEntry(
        'a',
        title: 'a2',
        content: 'Text',
        status: KnowledgeEntryStatus.published,
      );
      expect(edited.enabled, isFalse);
      expect(edited.sourceDocumentId, 'doc-1');

      await service.setDocumentEnabled('doc-1', false);
      expect(await service.getPublishedEntries(), isEmpty);
      await service.setDocumentEnabled('doc-1', true);
      expect(await service.getPublishedEntries(), hasLength(2));
    },
  );

  test('demo documents can be uploaded, listed and deleted', () async {
    final service = KnowledgeBaseService.forTesting();
    await service.uploadDocument('Handbook.pdf', Uint8List.fromList([1, 2, 3]));
    final documents = await service.getDocuments();
    expect(documents.single.fileName, 'Handbook.pdf');
    expect(documents.single.status, 'ready');
    await service.retryDocument(documents.single.id);
    expect((await service.getDocuments()).single.status, 'ready');
    await service.deleteDocument(documents.single.id);
    expect(await service.getDocuments(), isEmpty);
  });
}
