import 'package:flutter/material.dart';

import '../services/fox_setting.dart';
import '../theme/app_colors.dart';
import 'fox.dart';
import 'oasis_header.dart';

/// Top bar of the Student and Visitor chats.
class ChatHeader extends StatelessWidget {
  const ChatHeader({
    super.key,
    required this.subtitle,
    this.leading,
    this.trailing,
  });

  final String subtitle;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(leading == null ? 24 : 8, 12, 12, 8),
    child: Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 4)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FittedBox(
                fit: BoxFit.scaleDown,
                child: OasisLogo(height: 24),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
              ),
            ],
          ),
        ),
        const _FoxToggle(),
        ?trailing,
      ],
    ),
  );
}

class _FoxToggle extends StatelessWidget {
  const _FoxToggle();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: FoxSetting.isOn,
    builder: (context, isOn, _) => Tooltip(
      message: isOn ? 'Turn the fox off' : 'Turn the fox on',
      excludeFromSemantics: true,
      child: Semantics(
        label: 'Animated fox',
        toggled: isOn,
        excludeSemantics: true,
        onTap: FoxSetting.toggle,
        child: InkWell(
          onTap: FoxSetting.toggle,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: isOn ? 1 : 0.4,
                  child: const FoxFace(size: 32),
                ),
                Text(
                  isOn ? 'On' : 'Off',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: isOn ? AppColors.waterDeep : AppColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
