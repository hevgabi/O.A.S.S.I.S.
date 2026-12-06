import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../widgets/oasis_header.dart';

import '../app_routes.dart';
import '../services/chat_service.dart';
import '../theme/ui_constants.dart';
import '../widgets/visitor_message_bubble.dart';

class VisitorMessage {
  VisitorMessage({required this.text, required this.isUser, DateTime? sentAt})
    : sentAt = sentAt ?? DateTime.now();

  final String text;
  final bool isUser;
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

  bool get _canSend => _inputController.text.trim().isNotEmpty && !_isSending;

  @override
  void initState() {
    super.initState();
    _inputController.addListener(() => setState(() {}));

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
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
      _hasError = false;
      _failedText = null;
    });
    _scrollToBottom();
    _respond(text);
  }

  Future<void> _respond(String text) async {
    String? reply;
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
      _failedText = reply == null ? text : null;
      if (reply != null) {
        _messages.add(VisitorMessage(text: reply, isUser: false));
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
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: UiConstants.maxChatWidth,
            ),
            child: Column(
              children: [
                _buildHeader(),
                Expanded(
                  child: _messages.isEmpty
                      ? _buildEmptyState()
                      : _buildMessageList(),
                ),
                _buildInputBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return OasisHeader(
      height: 132,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'OASSIS',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                      color: AppColors.waterDeep,
                    ),
                  ),
                  Text(
                    'Visitor',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.earth,
                    ),
                  ),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: 'Back to sign in',
              child: TextButton(
                onPressed: _goBack,
                child: const Text('Back to sign in'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(UiConstants.dialogSpacing),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Ask OASSIS',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: UiConstants.titleSize,
                fontWeight: FontWeight.w700,
                color: UiConstants.black,
              ),
            ),
            const SizedBox(height: UiConstants.spaceSm),
            const Text(
              'Type a question about the campus below, or tap one of these to start.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: UiConstants.bodySize,
                color: UiConstants.mutedText,
              ),
            ),
            const SizedBox(height: UiConstants.spaceMd),
            for (final question in _suggestions)
              Padding(
                padding: const EdgeInsets.only(bottom: UiConstants.spaceSm),
                child: SizedBox(
                  height: UiConstants.minTapTarget + 4,
                  child: OutlinedButton(
                    onPressed: () => _submit(question),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.waterDeep,
                      side: const BorderSide(
                        color: AppColors.water,
                        width: UiConstants.borderWidth,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(UiConstants.radius),
                      ),
                    ),
                    child: Text(
                      question,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageList() {
    final extra = (_isSending || _hasError) ? 1 : 0;

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(
        horizontal: UiConstants.screenPadding,
        vertical: UiConstants.spaceSm,
      ),
      itemCount: _messages.length + extra,
      itemBuilder: (context, index) {
        if (index < _messages.length) {
          final message = _messages[index];
          return VisitorMessageBubble(
            text: message.text,
            isUser: message.isUser,
            sentAt: message.sentAt,
            isSample: !message.isUser && !VisitorReplyService.instance.isLive,
          );
        }
        return _isSending ? _buildTypingIndicator() : _buildErrorState();
      },
    );
  }

  Widget _buildTypingIndicator() {
    return Semantics(
      liveRegion: true,
      label: 'OASSIS is typing',
      excludeSemantics: true,
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            OasisAvatar(size: 40),
            SizedBox(width: 12),
            Text(
              'OASSIS is typing...',
              style: TextStyle(
                fontSize: 15,
                fontStyle: FontStyle.italic,
                color: UiConstants.mutedText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Container(
        padding: const EdgeInsets.all(UiConstants.spaceMd),
        decoration: BoxDecoration(
          border: Border.all(
            color: AppColors.earth,
            width: UiConstants.borderWidth,
          ),
          borderRadius: BorderRadius.circular(UiConstants.bubbleRadius),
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
            Semantics(
              button: true,
              label: 'Retry sending your question',
              child: OutlinedButton(
                onPressed: _retry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.waterDeep,
                  minimumSize: const Size(
                    UiConstants.minTapTarget,
                    UiConstants.minTapTarget,
                  ),
                  side: const BorderSide(
                    color: AppColors.water,
                    width: UiConstants.borderWidth,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(UiConstants.radius),
                  ),
                ),
                child: const Text('Retry', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      padding: const EdgeInsets.all(UiConstants.spaceMd),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: 'Type a message',
              textField: true,
              child: TextField(
                controller: _inputController,
                onSubmitted: (_) => _sendFromInput(),
                textInputAction: TextInputAction.send,
                decoration: UiConstants.inputDecoration('Type a message'),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            height: UiConstants.inputHeight,
            child: Semantics(
              button: true,
              label: 'Send message',
              child: ElevatedButton(
                onPressed: _canSend ? _sendFromInput : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.water,
                  foregroundColor: AppColors.white,
                  disabledBackgroundColor: AppColors.waterTint,
                  disabledForegroundColor: AppColors.inkMuted,
                  minimumSize: const Size(80, UiConstants.inputHeight),
                  elevation: 0,
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(UiConstants.radius),
                  ),
                ),
                child: _isSending
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.white,
                        ),
                      )
                    : const Text('Send', style: TextStyle(fontSize: 20)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
