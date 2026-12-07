import 'package:flutter/material.dart';

/// Keeps a chat at its latest message when the keyboard makes it shorter. Does
/// nothing while the user is reading older messages.
class KeepAtBottom extends StatefulWidget {
  const KeepAtBottom({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  @override
  State<KeepAtBottom> createState() => _KeepAtBottomState();
}

class _KeepAtBottomState extends State<KeepAtBottom> {
  double? _height;

  bool _onMetrics(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    final lost = (_height ?? 0) - metrics.viewportDimension;
    _height = metrics.viewportDimension;
    if (lost > 0 &&
        metrics.extentAfter <= lost + 1 &&
        widget.controller.hasClients) {
      widget.controller.jumpTo(widget.controller.position.maxScrollExtent);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: widget.child,
      );
}
