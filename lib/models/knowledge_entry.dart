enum KnowledgeEntryStatus { draft, pendingApproval, published }

/// Matches the category check constraint in migration 11.
enum KnowledgeCategory {
  enrollment('enrollment', 'Enrollment'),
  registrar('registrar', 'Registrar'),
  fees('fees', 'Fees and payments'),
  schedules('schedules', 'Schedules'),
  offices('offices', 'Offices and directions'),
  studentServices('student_services', 'Student services'),
  events('events', 'Events'),
  general('general', 'General');

  const KnowledgeCategory(this.value, this.label);

  final String value;
  final String label;

  static KnowledgeCategory fromValue(String? value) => values.firstWhere(
    (c) => c.value == value,
    orElse: () => KnowledgeCategory.general,
  );
}

class KnowledgeEntry {
  const KnowledgeEntry({
    required this.id,
    required this.title,
    required this.content,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.category = KnowledgeCategory.general,
    this.office,
    this.validUntil,
    this.enabled = true,
    this.sourceDocumentId,
    this.imageId,
  });

  final String id;
  final String title;
  final String content;
  final KnowledgeEntryStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final KnowledgeCategory category;

  /// Office or location the entry is about, e.g. "Registrar, ground floor".
  final String? office;

  /// Last day OASSIS may use the entry. Null means no end date.
  final DateTime? validUntil;

  /// False hides the entry from OASSIS without changing its status.
  final bool enabled;

  /// The official file this entry was read from, if any.
  final String? sourceDocumentId;

  /// Image shown under answers that use this entry, if any.
  final String? imageId;

  String get statusLabel => switch (status) {
    KnowledgeEntryStatus.draft => 'Draft',
    KnowledgeEntryStatus.pendingApproval => 'Pending approval',
    KnowledgeEntryStatus.published => 'Published',
  };

  bool get isExpired {
    final until = validUntil;
    if (until == null) return false;
    final now = DateTime.now();
    return DateTime(
      until.year,
      until.month,
      until.day,
    ).isBefore(DateTime(now.year, now.month, now.day));
  }

  KnowledgeEntry copyWith({
    String? title,
    String? content,
    KnowledgeEntryStatus? status,
    DateTime? updatedAt,
    KnowledgeCategory? category,
    String? office,
    DateTime? validUntil,
    bool? enabled,
  }) => KnowledgeEntry(
    id: id,
    title: title ?? this.title,
    content: content ?? this.content,
    status: status ?? this.status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    category: category ?? this.category,
    office: office ?? this.office,
    validUntil: validUntil ?? this.validUntil,
    enabled: enabled ?? this.enabled,
    sourceDocumentId: sourceDocumentId,
    imageId: imageId,
  );
}
