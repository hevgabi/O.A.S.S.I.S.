import 'package:flutter/material.dart';

import '../app_routes.dart';
import '../models/chat_message.dart';
import '../services/chat_service.dart';
import '../services/fox_setting.dart';
import '../theme/app_colors.dart';
import '../theme/ui_constants.dart';
import '../widgets/announcement_banner.dart';
import '../widgets/campus_map_button.dart';
import '../widgets/chat_header.dart';
import '../widgets/chat_message_input.dart';
import '../widgets/chat_welcome.dart';
import '../widgets/fox.dart';
import '../widgets/fox_stage.dart';
import '../widgets/keep_at_bottom.dart';
import '../widgets/visitor_message_bubble.dart';

class VisitorMessage {
  VisitorMessage({
    required this.text,
    required this.isUser,
    this.imageId,
    DateTime? sentAt,
  }) : sentAt = sentAt ?? DateTime.now();

  final String text;
  final bool isUser;
  final String? imageId;
  final DateTime sentAt;
}

class VisitorChatScreen extends StatefulWidget {
  const VisitorChatScreen({super.key});

  @override
  State<VisitorChatScreen> createState() => _VisitorChatScreenState();
}

class _VisitorChatScreenState extends State<VisitorChatScreen> {
  // Set to true to open the chat with a sample exchange instead of the empty state.
  static const bool _startWithSampleExchange = false;

  static const String _sampleReply = 'I can help you find it.';
  static const List<String> _suggestions = [
    'Where is the admissions office?',
    'Where can I find the registrar?',
  ];

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<VisitorMessage> _messages = [];

  bool _isSending = false;
  bool _hasError = false;
  String? _failedText;
  FoxMood _foxMood = FoxMood.idle;

  @override
  void initState() {
    super.initState();
    if (_startWithSampleExchange) {
      _messages.addAll([
        VisitorMessage(text: _suggestions.first, isUser: true),
        VisitorMessage(text: _sampleReply, isUser: false),
      ]);
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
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
        _scrollToBottom();
      }
    });
  }

  void _sendFromInput() {
    final text = _inputController.text.trim();
    if (text.isEmpty || _isSending) return;
    _inputController.clear();
    _submit(text);
  }

  void _submit(String text) {
    if (_isSending) return;

    setState(() {
      _messages.add(VisitorMessage(text: text, isUser: true));
      _isSending = true;
      _foxMood = FoxMood.think;
      _hasError = false;
      _failedText = null;
    });
    _scrollToBottom();
    _respond(text);
  }

  Future<void> _respond(String text) async {
    ({String text, String? imageId, ReplyMood mood})? reply;
    try {
      final earlier = _messages.take(_messages.length - 1).toList();
      reply = await VisitorReplyService.instance.reply(
        text,
        history: [
          for (final m in earlier.skip(
            earlier.length > 6 ? earlier.length - 6 : 0,
          ))
            {'role': m.isUser ? 'user' : 'oassis', 'content': m.text},
        ],
      );
    } catch (_) {
      reply = null;
    }
    if (!mounted) return;

    setState(() {
      _isSending = false;
      _hasError = reply == null;
      _foxMood = reply == null ? FoxMood.sorry : FoxMood.forReply(reply.mood);
      _failedText = reply == null ? text : null;
      if (reply != null) {
        _messages.add(
          VisitorMessage(
            text: reply.text,
            isUser: false,
            imageId: reply.imageId,
          ),
        );
      }
    });
    _scrollToBottom();
  }

  void _retry() {
    final text = _failedText;
    if (text == null || _isSending) return;

    setState(() {
      _hasError = false;
      _isSending = true;
      _foxMood = FoxMood.think;
    });
    _scrollToBottom();
    _respond(text);
  }

  void _goBack() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            ChatHeader(
              subtitle: 'Visitor',
              trailing: TextButton(
                onPressed: _goBack,
                child: const Text('Back to sign in'),
              ),
            ),
            const AnnouncementBanner(),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: UiConstants.maxChatWidth,
                  ),
                  child: _messages.isEmpty
                      ? ChatWelcome(
                          title: 'Hi, visitor!',
                          message: 'Ask me about the campus.',
                          suggestions: _suggestions,
                          onSelected: _submit,
                        )
                      : ValueListenableBuilder(
                          valueListenable: FoxSetting.isOn,
                          builder: (context, foxOn, _) =>
                              _buildMessageList(foxOn),
                        ),
                ),
              ),
            ),
            // Hidden while the keyboard is open, so the chat keeps its room.
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: UiConstants.maxChatWidth,
                  ),
                  child: const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: CampusMapButton(),
                    ),
                  ),
                ),
              ),
            ChatMessageInput(
              controller: _inputController,
              onSend: _sendFromInput,
              isSending: _isSending,
            ),
          ],
        ),
      ),
    );
  }

  Widget _foxStage() {
    final last = _messages.last;
    return FoxStage(
      mood: _foxMood,
      onMoodDone: () => setState(() => _foxMood = FoxMood.idle),
      isThinking: _isSending,
      text: _hasError
          ? 'I could not respond. Check your connection, then tap Retry to '
                'send your question again.'
          : last.text,
      imageId: _hasError ? null : last.imageId,
      action: _hasError ? _retryButton() : null,
      beside: _isSending || _hasError
          ? null
          : Text(
              VisitorMessageBubble.caption(
                last.sentAt,
                isSample: !VisitorReplyService.instance.isLive,
              ),
              style: const TextStyle(
                fontSize: UiConstants.captionSize,
                color: AppColors.inkMuted,
              ),
            ),
    );
  }

  Widget _buildMessageList(bool foxOn) {
    // The fox says the latest reply, so the list leaves it out.
    final listed =
        _messages.length -
        (foxOn && !_isSending && !_messages.last.isUser ? 1 : 0);
    final extra = (foxOn || _isSending || _hasError) ? 1 : 0;

    return KeepAtBottom(
      controller: _scrollController,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        itemCount: listed + extra,
        itemBuilder: (context, index) {
          if (index < listed) {
            final message = _messages[index];
            return VisitorMessageBubble(
              text: message.text,
              isUser: message.isUser,
              sentAt: message.sentAt,
              imageId: message.imageId,
              isSample: !message.isUser && !VisitorReplyService.instance.isLive,
            );
          }
          if (foxOn) return _foxStage();
          return _isSending ? const TypingRow() : _buildErrorState();
        },
      ),
    );
  }

  Widget _retryButton() => Semantics(
    button: true,
    label: 'Retry sending your question',
    child: OutlinedButton(onPressed: _retry, child: const Text('Retry')),
  );

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Container(
        padding: const EdgeInsets.all(UiConstants.spaceMd),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'OASSIS could not respond.',
              style: TextStyle(
                fontSize: UiConstants.bodySize,
                fontWeight: FontWeight.w700,
                color: UiConstants.black,
              ),
            ),
            const SizedBox(height: UiConstants.spaceXs),
            const Text(
              'Check your connection, then tap Retry to send your question again.',
              style: TextStyle(fontSize: 15, color: UiConstants.mutedText),
            ),
            const SizedBox(height: UiConstants.spaceSm),
            _retryButton(),
          ],
        ),
      ),
    );
  }
}
