// Shared named colors for OASSIS screens: water blue, sand brown, and white.
// Reference values come from wireframes/03-blue-brown.

import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Water blue
  static const water = Color(0xFF1675B8);
  static const waterLight = Color(0xFF4FA6DC);
  static const waterDeep = Color(0xFF0E4F7E);
  static const waterTint = Color(0xFFDCEBF6);

  // Sand brown
  static const earth = Color(0xFF8A5A3B);
  static const earthDeep = Color(0xFF5E3A24);
  static const sand = Color(0xFFD8B98A);
  static const sandSoft = Color(0xFFECE1CE);
  static const neutralTint = Color(0xFFF0EBE1);

  // Surfaces and text
  static const white = Color(0xFFFFFFFF);
  static const background = Color(0xFFF6F1E8);
  static const line = Color(0xFFE4D8C3);
  static const ink = Color(0xFF1F2A33);
  static const inkMuted = Color(0xFF5B6770);
  static const error = Color(0xFFB3261E);

  // Kept for older references.
  static const text = ink;
}
