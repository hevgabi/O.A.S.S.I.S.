import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Shared UI values for the Entry, Splash, and Visitor Chat screens.
/// Water blue, sand brown, and white palette (see app_colors.dart).
class UiConstants {
  UiConstants._();

  // Colors
  static const Color black = AppColors.ink;
  static const Color fieldGray = AppColors.white;
  static const Color bubbleGray = AppColors.sandSoft;
  static const Color buttonGray = AppColors.water;
  static const Color lightButtonGray = AppColors.waterTint;
  static const Color borderGray = AppColors.line;
  static const Color mutedText = AppColors.inkMuted;

  // Spacing
  static const double screenPadding = 20;
  static const double spaceXs = 5;
  static const double spaceSm = 10;
  static const double spaceMd = 16;
  static const double spaceLg = 26;
  static const double spaceXl = 34;
  static const double dialogSpacing = 24;

  // Text sizes
  static const double headingSize = 38;
  static const double titleSize = 24;
  static const double labelSize = 18;
  static const double bodySize = 17;
  static const double captionSize = 12;

  // Controls
  static const double inputHeight = 58;
  static const double buttonHeight = 58;
  static const double minTapTarget = 48;

  // Borders and radius
  static const double borderWidth = 1.2;
  static const double focusedBorderWidth = 1.5;
  static const double radius = 9;
  static const double bubbleRadius = 13;

  // Layout
  static const double maxFormWidth = 440;
  static const double maxChatWidth = 600;

  /// Shared text field look. Colors and borders come from the app theme.
  static InputDecoration inputDecoration(String hint, {String? errorText}) {
    return InputDecoration(
      hintText: hint,
      errorText: errorText,
      errorMaxLines: 2,
    );
  }
}
