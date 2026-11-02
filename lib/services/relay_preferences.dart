import 'package:shared_preferences/shared_preferences.dart';

class RelayPreferences {
  static const String _keyAutoOpenEntry = 'relay_auto_open_entry';
  static const String _keyAutoOpenExit = 'relay_auto_open_exit';
  static const String _keyRelayChannel = 'relay_channel_index';
  static const String _keyPulseMode = 'relay_pulse_mode';
  static const String _keyPulseDuration = 'relay_pulse_duration_ms';

  static Future<bool> isAutoOpenOnEntry() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAutoOpenEntry) ?? true;
  }

  static Future<void> setAutoOpenOnEntry(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoOpenEntry, value);
  }

  static Future<bool> isAutoOpenOnExit() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAutoOpenExit) ?? true;
  }

  static Future<void> setAutoOpenOnExit(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoOpenExit, value);
  }

  static Future<int> getRelayChannel() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyRelayChannel) ?? 1;
  }

  static Future<void> setRelayChannel(int channel) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyRelayChannel, channel);
  }

  static Future<bool> isPulseMode() async {
    final prefs = await SharedPreferences.getInstance();
    // Default to false: single command A0 01 01 A2 as per module spec
    return prefs.getBool(_keyPulseMode) ?? false;
  }

  static Future<void> setPulseMode(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyPulseMode, value);
  }

  static Future<int> getPulseDurationMs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyPulseDuration) ?? 500;
  }

  static Future<void> setPulseDurationMs(int durationMs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyPulseDuration, durationMs);
  }
}

