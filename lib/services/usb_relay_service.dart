import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'relay_preferences.dart';

class UsbRelayService {
  static const MethodChannel _channel = MethodChannel('COM.PARKMYWHEELS/RELAY');

  /// Check if a supported USB Relay board (CH340/etc) is physically connected.
  static Future<bool> isRelayConnected() async {
    try {
      final result = await _channel.invokeMethod<bool>('isDeviceConnected');
      return result ?? false;
    } catch (e) {
      if (kDebugMode) {
        print('UsbRelayService.isRelayConnected error: $e');
      }
      return false;
    }
  }

  /// Get detailed hardware & permission status of the connected USB relay.
  static Future<Map<String, dynamic>> getDeviceStatus() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('getDeviceStatus');
      return result ?? {'connected': false, 'hasPermission': false};
    } catch (e) {
      if (kDebugMode) {
        print('UsbRelayService.getDeviceStatus error: $e');
      }
      return {'connected': false, 'hasPermission': false, 'error': e.toString()};
    }
  }

  /// Request USB host permission for the attached relay device.
  static Future<Map<String, dynamic>> requestPermission() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('requestPermission');
      return result ?? {'success': false, 'message': 'Unknown error'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Open first relay: Sends HEX command A0 01 01 A2 (or A0 02 01 A3 for relay 2)
  static Future<Map<String, dynamic>> openGate({int? channel}) async {
    try {
      final relayChannel = channel ?? await RelayPreferences.getRelayChannel();
      final result = await _channel.invokeMapMethod<String, dynamic>('openRelay', {
        'relayNumber': relayChannel,
      });
      if (kDebugMode) {
        print('UsbRelayService.openGate result: $result');
      }
      return result ?? {'success': false, 'message': 'No response from native helper'};
    } catch (e) {
      if (kDebugMode) {
        print('UsbRelayService.openGate error: $e');
      }
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Close first relay: Sends HEX command A0 01 00 A1 (or A0 02 00 A2 for relay 2)
  static Future<Map<String, dynamic>> closeGate({int? channel}) async {
    try {
      final relayChannel = channel ?? await RelayPreferences.getRelayChannel();
      final result = await _channel.invokeMapMethod<String, dynamic>('closeRelay', {
        'relayNumber': relayChannel,
      });
      if (kDebugMode) {
        print('UsbRelayService.closeGate result: $result');
      }
      return result ?? {'success': false, 'message': 'No response from native helper'};
    } catch (e) {
      if (kDebugMode) {
        print('UsbRelayService.closeGate error: $e');
      }
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Momentary pulse (Open -> wait delayMs -> Close)
  static Future<Map<String, dynamic>> pulseGate({int? channel, int? durationMs}) async {
    try {
      final relayChannel = channel ?? await RelayPreferences.getRelayChannel();
      final delay = durationMs ?? await RelayPreferences.getPulseDurationMs();
      final result = await _channel.invokeMapMethod<String, dynamic>('pulseRelay', {
        'relayNumber': relayChannel,
        'delayMs': delay,
      });
      if (kDebugMode) {
        print('UsbRelayService.pulseGate result: $result');
      }
      return result ?? {'success': false, 'message': 'No response from native helper'};
    } catch (e) {
      if (kDebugMode) {
        print('UsbRelayService.pulseGate error: $e');
      }
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Automatically open barrier if enabled in user preferences for event ('entry' or 'exit').
  /// Never throws so it won't interrupt booking or printing flows if relay is disconnected.
  static Future<void> autoOpenIfEnabled({required String event}) async {
    try {
      bool shouldOpen = false;
      if (event == 'entry') {
        shouldOpen = await RelayPreferences.isAutoOpenOnEntry();
      } else if (event == 'exit') {
        shouldOpen = await RelayPreferences.isAutoOpenOnExit();
      }

      if (!shouldOpen) return;

      final isConnected = await isRelayConnected();
      if (!isConnected) {
        if (kDebugMode) {
          print('UsbRelayService: auto-open skipped, USB relay not connected');
        }
        return;
      }

      final isPulse = await RelayPreferences.isPulseMode();
      if (isPulse) {
        await pulseGate();
      } else {
        await openGate();
      }
    } catch (e) {
      if (kDebugMode) {
        print('UsbRelayService.autoOpenIfEnabled error: $e');
      }
    }
  }
}

