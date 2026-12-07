enum MessageAuthor { student, oassis }

enum MessageDeliveryState { pending, sent, failed }

/// How the fox looks while it says a reply. Sent with a new reply and not
/// stored, so messages loaded later have none.
enum ReplyMood {
  happy,
  concerned,
  neutral;

  static ReplyMood parse(Object? value) =>
      values.asNameMap()[value] ?? ReplyMood.neutral;
}

/// Persistent message data returned by the Student chat backend.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.author,
    required this.content,
    required this.createdAt,
    this.editedAt,
    this.archivedAt,
    this.imageId,
    this.mood = ReplyMood.neutral,
    this.deliveryState = MessageDeliveryState.sent,
  });

  final String id;
  final String conversationId;
  final MessageAuthor author;
  final String content;
  final DateTime createdAt;
  final DateTime? editedAt;
  final DateTime? archivedAt;

  /// Image of the knowledge entry an OASSIS response used, if any.
  final String? imageId;
  final ReplyMood mood;
  final MessageDeliveryState deliveryState;

  bool get isStudentMessage => author == MessageAuthor.student;

  bool get isOassisResponse => author == MessageAuthor.oassis;

  bool get isArchived => archivedAt != null;

  ChatMessage copyWith({
    String? content,
    DateTime? editedAt,
    DateTime? archivedAt,
    MessageDeliveryState? deliveryState,
  }) => ChatMessage(
    id: id,
    conversationId: conversationId,
    author: author,
    content: content ?? this.content,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    archivedAt: archivedAt ?? this.archivedAt,
    imageId: imageId,
    mood: mood,
    deliveryState: deliveryState ?? this.deliveryState,
  );
}
