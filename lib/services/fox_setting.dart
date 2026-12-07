import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the animated fox shows in the chats. Saved on this device.
class FoxSetting {
  FoxSetting._();

  static const _key = 'fox_on';
  static final isOn = ValueNotifier<bool>(true);

  static Future<void> load() async {
    try {
      final saved = await SharedPreferences.getInstance();
      isOn.value = saved.getBool(_key) ?? true;
    } catch (_) {
      // The app still opens, with the fox on.
    }
  }

  static Future<void> toggle() async {
    isOn.value = !isOn.value;
    try {
      final saved = await SharedPreferences.getInstance();
      await saved.setBool(_key, isOn.value);
    } catch (_) {
      // The choice still applies until the app closes.
    }
  }
}
