import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/ui_constants.dart';

import '../app_routes.dart';
import '../models/chat_message.dart';
import '../models/response_feedback.dart';
import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../services/fox_setting.dart';
import '../services/profile_service.dart';
import '../widgets/announcement_banner.dart';
import '../widgets/app_menu.dart';
import '../widgets/chat_header.dart';
import '../widgets/chat_message_bubble.dart';
import '../widgets/chat_message_input.dart';
import '../widgets/chat_welcome.dart';
import '../widgets/fox.dart';
import '../widgets/fox_stage.dart';
import '../widgets/keep_at_bottom.dart';
import '../widgets/response_feedback_controls.dart';
import 'profile_screen.dart';

class StudentChatScreen extends StatefulWidget {
  const StudentChatScreen({super.key});

  @override
  State<StudentChatScreen> createState() => _StudentChatScreenState();
}

class _StudentChatScreenState extends State<StudentChatScreen> {
  static const _suggestions = [
    'Where is the admissions office?',
    'Where can I find the registrar?',
    'I had a rough day.',
  ];

  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final ChatService _chatService = StudentChatServices.current;
  final Map<String, ResponseRating> _ratings = {};

  List<ChatMessage> _messages = [];
  String? _nickname;
  Uint8List? _photo;
  String? _conversationId;
  String? _olderCursor;
  String? _loadError;
  bool _isLoading = true;
  bool _isLoadingOlder = false;
  bool _isSending = false;
  FoxMood _foxMood = FoxMood.idle;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadInitialMessages();
    _loadProfile();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadInitialMessages() async {
    final user = AuthService.instance.currentUser;
    if (user == null || !AuthService.instance.isStudent) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final conversation = await _chatService.getOrCreateStudentConversation(
        studentId: user.id,
      );
      final page = await _chatService.fetchMessages(
        conversationId: conversation.id,
      );
      final ratings = await _readRatings(page.messages);
      if (!mounted) return;
      setState(() {
        _conversationId = conversation.id;
        _messages = page.messages.reversed.toList();
        _olderCursor = page.nextOlderCursor;
        _ratings
          ..clear()
          ..addAll(ratings);
        _isLoading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    } on ChatOperationException catch (error) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to load your Student conversation.';
        });
      }
    }
  }

  Future<Map<String, ResponseRating>> _readRatings(
    Iterable<ChatMessage> messages,
  ) async {
    final responses = messages.where((message) => message.isOassisResponse);
    final entries = await Future.wait(
      responses.map((message) async {
        final feedback = await _chatService.fetchResponseFeedback(
          responseMessageId: message.id,
        );
        return MapEntry(message.id, feedback?.rating);
      }),
    );
    return {
      for (final entry in entries)
        if (entry.value != null) entry.key: entry.value!,
    };
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels <= 80) {
      _loadOlderMessages();
    }
  }

  Future<void> _loadOlderMessages() async {
    final cursor = _olderCursor;
    final conversationId = _conversationId;
    if (_isLoadingOlder || cursor == null || conversationId == null) return;
    setState(() => _isLoadingOlder = true);
    final oldPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : 0.0;
    final oldMaxExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;
    try {
      final page = await _chatService.fetchMessages(
        conversationId: conversationId,
        beforeCursor: cursor,
      );
      final ratings = await _readRatings(page.messages);
      if (!mounted) return;
      setState(() {
        final existingIds = _messages.map((message) => message.id).toSet();
        final older = page.messages.reversed.where(
          (message) => !existingIds.contains(message.id),
        );
        _messages = [...older, ..._messages];
        _olderCursor = page.nextOlderCursor;
        _ratings.addAll(ratings);
        _isLoadingOlder = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final addedExtent =
            _scrollController.position.maxScrollExtent - oldMaxExtent;
        _scrollController.jumpTo(oldPixels + addedExtent);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _isLoadingOlder = false);
        _showMessage('Unable to load older messages. Please try again.');
      }
    }
  }

  Future<void> _handleSend({ChatMessage? retryMessage}) async {
    final conversationId = _conversationId;
    final content = retryMessage?.content ?? _messageController.text.trim();
    if (_isSending || conversationId == null || content.isEmpty) return;

    final pending =
        retryMessage?.copyWith(deliveryState: MessageDeliveryState.pending) ??
        ChatMessage(
          id: 'local-${DateTime.now().microsecondsSinceEpoch}',
          conversationId: conversationId,
          author: MessageAuthor.student,
          content: content,
          createdAt: DateTime.now(),
          deliveryState: MessageDeliveryState.pending,
        );
    setState(() {
      _isSending = true;
      _foxMood = FoxMood.think;
      _messages = retryMessage == null
          ? [..._messages, pending]
          : _messages
                .map(
                  (message) =>
                      message.id == retryMessage.id ? pending : message,
                )
                .toList();
      _messageController.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());

    try {
      final savedMessages = await _chatService.sendStudentMessage(
        conversationId: conversationId,
        content: content,
      );
      if (!mounted) return;
      setState(() {
        _messages = [
          for (final message in _messages)
            if (message.id == pending.id) savedMessages.first else message,
          if (savedMessages.length > 1) ...savedMessages.skip(1),
        ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _isSending = false;
        _foxMood = savedMessages.length > 1
            ? FoxMood.forReply(savedMessages.last.mood)
            : FoxMood.sorry;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
      if (savedMessages.length == 1) {
        _showMessage('Message sent, but OASSIS could not reply right now.');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messages = _messages
            .map(
              (message) => message.id == pending.id
                  ? message.copyWith(deliveryState: MessageDeliveryState.failed)
                  : message,
            )
            .toList();
        _isSending = false;
        _foxMood = FoxMood.sorry;
      });
      _showMessage(
        error is ChatOperationException
            ? error.message
            : 'Message failed to send.',
      );
    }
  }

  Future<void> _editMessage(ChatMessage message) async {
    final controller = TextEditingController(text: message.content);
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Update your message'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.isEmpty || text == message.content) return;
    try {
      final updated = await _chatService.editStudentMessage(
        messageId: message.id,
        content: text,
      );
      if (!mounted) return;
      setState(() {
        _messages = _messages
            .map((item) => item.id == updated.id ? updated : item)
            .toList();
      });
    } catch (error) {
      _showMessage('Unable to save that edit.');
    }
  }

  Future<void> _deleteMessage(ChatMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text(
          'Your message and the reply to it will be removed from this chat, '
          'and OASSIS will forget what it learned from them. If it is a campus question, a copy '
          'stays in the admin logs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _chatService.archiveStudentMessage(messageId: message.id);
      if (!mounted) return;
      setState(() {
        final index = _messages.indexWhere((item) => item.id == message.id);
        if (index < 0) return;
        final next = index + 1;
        final hasReply =
            next < _messages.length && _messages[next].isOassisResponse;
        _messages = [..._messages]
          ..removeRange(index, hasReply ? next + 1 : next);
      });
    } catch (_) {
      _showMessage('Unable to delete that message.');
    }
  }

  Future<void> _saveFeedback(ChatMessage message, FeedbackType value) async {
    try {
      final feedback = await _chatService.upsertResponseFeedback(
        responseMessageId: message.id,
        rating: value == FeedbackType.up
            ? ResponseRating.up
            : ResponseRating.down,
      );
      if (!mounted) return;
      setState(() {
        _ratings[message.id] = feedback.rating;
        if (value == FeedbackType.up && !_isSending) _foxMood = FoxMood.wave;
      });
    } catch (_) {
      _showMessage('Unable to save feedback.');
    }
  }

  Future<void> _scrollToBottom() async {
    if (!mounted || !_scrollController.hasClients) return;
    final bottom = _scrollController.position.maxScrollExtent;
    await _scrollController.animateTo(
      bottom,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
    // The list guesses its length until the last items are built.
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels == bottom && position.maxScrollExtent > bottom) {
      await _scrollToBottom();
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadProfile() async {
    try {
      final details = await ProfileService.instance.getDetails();
      final photo = details?.hasPhoto == true
          ? await ProfileService.instance.getPhoto()
          : null;
      if (!mounted) return;
      setState(() {
        _nickname = details?.nickname;
        _photo = photo;
      });
    } catch (_) {
      // The chat works without it; the header shows the defaults.
    }
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).pushNamed(AppRoutes.profile);
    if (mounted) _loadProfile();
  }

  Future<void> _changePassword() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const ChangePasswordDialog(),
    );
    if (changed == true) _showMessage('Password changed.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    drawer: AppMenu(
      title: _nickname ?? 'Student',
      photo: _photo,
      items: [
        (icon: Icons.person_outline, label: 'Profile', onTap: _openProfile),
        (
          icon: Icons.lock_outline,
          label: 'Change password',
          onTap: _changePassword,
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          ChatHeader(
            leading: const DrawerButton(),
            subtitle: _nickname ?? 'Student',
          ),
          const AnnouncementBanner(),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: UiConstants.maxChatWidth,
                ),
                child: ValueListenableBuilder(
                  valueListenable: FoxSetting.isOn,
                  builder: (context, foxOn, _) => _messageList(foxOn),
                ),
              ),
            ),
          ),
          ChatMessageInput(
            controller: _messageController,
            onSend: _handleSend,
            isSending: _isSending,
          ),
        ],
      ),
    ),
  );

  /// The latest Student message got no OASSIS reply, e.g. the reply call
  /// failed after the message was saved.
  bool get _lastMessageUnanswered {
    if (_isSending || _messages.isEmpty) return false;
    final last = _messages.last;
    return last.isStudentMessage &&
        last.deliveryState == MessageDeliveryState.sent;
  }

  Future<void> _askAgain(ChatMessage message) async {
    setState(() {
      _isSending = true;
      _foxMood = FoxMood.think;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    final reply = await _chatService.requestReply(messageId: message.id);
    if (!mounted) return;
    setState(() {
      _isSending = false;
      _foxMood = reply == null ? FoxMood.sorry : FoxMood.forReply(reply.mood);
      if (reply != null) _messages = [..._messages, reply];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    if (reply == null) {
      _showMessage('OASSIS still could not reply. Try again in a moment.');
    }
  }

  void _sendSuggestion(String question) {
    _messageController.text = question;
    _handleSend();
  }

  Widget _welcome() => ChatWelcome(
    title: _nickname == null ? 'Hi there!' : 'Hi, $_nickname!',
    message: 'Ask me about campus, or tell me how your day is going.',
    suggestions: _suggestions,
    note:
        'Admins can see the questions you ask and the campus answers. Personal '
        'messages, like how you feel, are kept out of their logs.',
    onSelected: _isSending ? null : _sendSuggestion,
  );

  FeedbackType? _feedbackFor(ChatMessage message) =>
      switch (_ratings[message.id]) {
        ResponseRating.up => FeedbackType.up,
        ResponseRating.down => FeedbackType.down,
        null => null,
      };

  Widget _foxStage() {
    final last = _messages.last;
    final isReply = last.isOassisResponse;
    return FoxStage(
      mood: _foxMood,
      onMoodDone: () => setState(() => _foxMood = FoxMood.idle),
      isThinking: _isSending,
      text: isReply
          ? last.content
          : last.deliveryState == MessageDeliveryState.failed
          ? 'Your message was not sent. Tap Retry to send it again.'
          : 'I could not reply right now. Tap "Ask OASSIS again" to retry.',
      imageId: isReply ? last.imageId : null,
      beside: isReply && !_isSending
          ? ResponseFeedbackControls(
              value: _feedbackFor(last),
              onChanged: (value) => _saveFeedback(last, value),
            )
          : null,
    );
  }

  Widget _messageList(bool foxOn) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _loadInitialMessages,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return _welcome();
    }
    // The fox says the latest reply, so the list leaves it out.
    final listed =
        _messages.length -
        (foxOn && !_isSending && _messages.last.isOassisResponse ? 1 : 0);
    return KeepAtBottom(
      controller: _scrollController,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        itemCount:
            listed + (_isLoadingOlder ? 1 : 0) + (foxOn || _isSending ? 1 : 0),
        itemBuilder: (context, index) {
          if (_isLoadingOlder && index == 0) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (index == listed + (_isLoadingOlder ? 1 : 0)) {
            return foxOn ? _foxStage() : const TypingRow();
          }
          final message = _messages[index - (_isLoadingOlder ? 1 : 0)];
          final bubble = ChatMessageBubble(
            text: message.content,
            imageId: message.imageId,
            isUser: message.isStudentMessage,
            isPending: message.deliveryState == MessageDeliveryState.pending,
            isFailed: message.deliveryState == MessageDeliveryState.failed,
            onRetry: message.deliveryState == MessageDeliveryState.failed
                ? () => _handleSend(retryMessage: message)
                : null,
            onEdit: message.isStudentMessage
                ? () => _editMessage(message)
                : null,
            onDelete: message.isStudentMessage && !_isSending
                ? () => _deleteMessage(message)
                : null,
            feedback: _feedbackFor(message),
            onFeedbackChanged: message.isOassisResponse
                ? (value) => _saveFeedback(message, value)
                : null,
          );
          final askAgain =
              _lastMessageUnanswered && identical(message, _messages.last);
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: askAgain
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      bubble,
                      TextButton.icon(
                        onPressed: () => _askAgain(message),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Ask OASSIS again'),
                      ),
                    ],
                  )
                : bubble,
          );
        },
      ),
    );
  }
}
