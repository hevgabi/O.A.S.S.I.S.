import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum FeedbackType { up, down }

class ResponseFeedbackControls extends StatelessWidget {
  const ResponseFeedbackControls({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final FeedbackType? value;
  final ValueChanged<FeedbackType> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _FeedbackButton(
        icon: value == FeedbackType.up
            ? Icons.thumb_up_alt
            : Icons.thumb_up_alt_outlined,
        label: 'Helpful',
        selected: value == FeedbackType.up,
        selectedFill: AppColors.waterTint,
        selectedColor: AppColors.water,
        onTap: () => onChanged(FeedbackType.up),
      ),
      const SizedBox(width: 8),
      _FeedbackButton(
        icon: value == FeedbackType.down
            ? Icons.thumb_down_alt
            : Icons.thumb_down_alt_outlined,
        label: 'Not helpful',
        selected: value == FeedbackType.down,
        selectedFill: AppColors.sandSoft,
        selectedColor: AppColors.earth,
        onTap: () => onChanged(FeedbackType.down),
      ),
    ],
  );
}

class _FeedbackButton extends StatelessWidget {
  const _FeedbackButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.selectedFill,
    required this.selectedColor,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final Color selectedFill;
  final Color selectedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: InkResponse(
      onTap: onTap,
      radius: 26,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? selectedFill : AppColors.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? selectedColor : AppColors.line,
            width: selected ? 1.6 : 1.2,
          ),
        ),
        child: Icon(
          icon,
          color: selected ? selectedColor : AppColors.inkMuted,
          size: 20,
        ),
      ),
    ),
  );
}
