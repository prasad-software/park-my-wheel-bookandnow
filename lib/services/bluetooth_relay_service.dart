import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywheels/main.dart' show navigatorKey;

enum RelayConnectionState {
  disconnected,
  connecting,
  connected,
}

class BluetoothRelayDevice {
  final String name;
  final String address;

  const BluetoothRelayDevice({
    required this.name,
    required this.address,
  });

  factory BluetoothRelayDevice.fromMap(Map<dynamic, dynamic> map) {
    return BluetoothRelayDevice(
      name: (map['name'] ?? 'Unknown Device').toString(),
      address: (map['address'] ?? '').toString(),
    );
  }

  Map<String, String> toMap() {
    return {
      'name': name,
      'address': address,
    };
  }
}

class BluetoothRelayService {
  static const MethodChannel _channel =
      MethodChannel('com.park.mywheels/bluetooth_relay');

  static const String keyRelayMac = 'relay_device_mac';
  static const String keyRelayName = 'relay_device_name';

  static final BluetoothRelayService _instance =
      BluetoothRelayService._internal();

  factory BluetoothRelayService() => _instance;

  final ValueNotifier<RelayConnectionState> _connectionStateNotifier =
      ValueNotifier<RelayConnectionState>(RelayConnectionState.disconnected);
  ValueNotifier<RelayConnectionState> get connectionStateNotifier =>
      _connectionStateNotifier;
  RelayConnectionState get connectionState => _connectionStateNotifier.value;
  bool get isConnected =>
      _connectionStateNotifier.value == RelayConnectionState.connected;

  bool _isRequestInProgress = false;
  bool get isRequestInProgress => _isRequestInProgress;

  BluetoothRelayService._internal() {
    _channel.setMethodCallHandler(_handleNativeMethodCall);
  }

  Future<dynamic> _handleNativeMethodCall(MethodCall call) async {
    if (call.method == 'onRelayStatusChanged') {
      try {
        final dynamic args = call.arguments;
        if (args is Map) {
          final status = args['status']?.toString();
          if (status == 'CONNECTED') {
            _connectionStateNotifier.value = RelayConnectionState.connected;
          } else if (status == 'CONNECTING') {
            _connectionStateNotifier.value = RelayConnectionState.connecting;
          } else {
            _connectionStateNotifier.value = RelayConnectionState.disconnected;
          }
        }
      } catch (e) {
        developer.log('Error handling relay status event: $e',
            name: 'BluetoothRelayService');
      }
    }
    return null;
  }

  /// Connects to a specific relay device or the saved relay device, keeping the connection open.
  Future<bool> connect({String? macAddress}) async {
    try {
      String targetMac = macAddress?.trim() ?? '';
      if (targetMac.isEmpty) {
        final saved = await getSavedDevice();
        targetMac = saved?.address.trim() ?? '';
      }
      if (targetMac.isEmpty) {
        _connectionStateNotifier.value = RelayConnectionState.disconnected;
        return false;
      }

      _connectionStateNotifier.value = RelayConnectionState.connecting;
      final bool? success = await _channel.invokeMethod<bool>('connectRelay', {
        'macAddress': targetMac,
      });

      if (success == true) {
        _connectionStateNotifier.value = RelayConnectionState.connected;
        return true;
      } else {
        _connectionStateNotifier.value = RelayConnectionState.disconnected;
        return false;
      }
    } catch (e) {
      developer.log('Error connecting to relay: $e',
          name: 'BluetoothRelayService');
      _connectionStateNotifier.value = RelayConnectionState.disconnected;
      return false;
    }
  }

  /// Automatically connects to saved device in background on app launch or dashboard init.
  Future<void> autoConnect() async {
    try {
      final saved = await getSavedDevice();
      if (saved != null && saved.address.isNotEmpty) {
        if (_connectionStateNotifier.value == RelayConnectionState.disconnected) {
          developer.log(
            'Auto-connecting persistent link to ${saved.name} (${saved.address})...',
            name: 'BluetoothRelayService',
          );
          await connect(macAddress: saved.address);
        }
      }
    } catch (e) {
      developer.log('autoConnect error: $e', name: 'BluetoothRelayService');
    }
  }

  /// Explicitly disconnects from the relay.
  Future<void> disconnect() async {
    try {
      await _channel.invokeMethod('disconnectRelay');
      _connectionStateNotifier.value = RelayConnectionState.disconnected;
    } catch (e) {
      developer.log('Error disconnecting relay: $e',
          name: 'BluetoothRelayService');
    }
  }

  /// Queries the native layer for live connection status.
  Future<Map<String, dynamic>> checkRelayStatus() async {
    try {
      final Map<dynamic, dynamic>? res =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('getRelayStatus');
      if (res != null) {
        final isConn = res['isConnected'] == true;
        final isConnG = res['isConnecting'] == true;
        if (isConn) {
          _connectionStateNotifier.value = RelayConnectionState.connected;
        } else if (isConnG) {
          _connectionStateNotifier.value = RelayConnectionState.connecting;
        } else {
          _connectionStateNotifier.value = RelayConnectionState.disconnected;
        }
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      developer.log('Error checking relay status: $e',
          name: 'BluetoothRelayService');
    }
    return {};
  }

  /// Retrieve the list of paired Bluetooth devices from the Android system
  Future<List<BluetoothRelayDevice>> getPairedDevices() async {
    try {
      final List<dynamic>? rawList =
          await _channel.invokeMethod<List<dynamic>>('getPairedDevices');
      if (rawList == null) return [];
      return rawList
          .map((item) =>
              BluetoothRelayDevice.fromMap(item as Map<dynamic, dynamic>))
          .where((d) => d.address.isNotEmpty)
          .toList();
    } on PlatformException catch (e) {
      developer.log(
        'PlatformException in getPairedDevices: ${e.code} - ${e.message}',
        name: 'BluetoothRelayService',
      );
      return [];
    } catch (e) {
      developer.log(
        'Error in getPairedDevices: $e',
        name: 'BluetoothRelayService',
      );
      return [];
    }
  }

  /// Retrieve saved relay device from SharedPreferences
  Future<BluetoothRelayDevice?> getSavedDevice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final mac = prefs.getString(keyRelayMac);
      final name = prefs.getString(keyRelayName) ?? 'Relay Barrier';
      if (mac != null && mac.trim().isNotEmpty) {
        return BluetoothRelayDevice(name: name, address: mac.trim());
      }
    } catch (e) {
      developer.log(
        'Error reading saved relay device: $e',
        name: 'BluetoothRelayService',
      );
    }
    return null;
  }

  /// Save selected device to SharedPreferences and connect immediately
  Future<void> saveDevice(String name, String macAddress) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keyRelayMac, macAddress.trim());
      await prefs.setString(keyRelayName, name.trim());
      // Connect to the newly saved device and keep persistent link
      connect(macAddress: macAddress.trim());
    } catch (e) {
      developer.log(
        'Error saving relay device: $e',
        name: 'BluetoothRelayService',
      );
    }
  }

  /// Clear saved relay device and disconnect
  Future<void> clearSavedDevice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(keyRelayMac);
      await prefs.remove(keyRelayName);
      disconnect();
    } catch (e) {
      developer.log(
        'Error clearing relay device: $e',
        name: 'BluetoothRelayService',
      );
    }
  }

  void _showToast(String msg, {Color? backgroundColor}) {
    final BuildContext? targetContext = navigatorKey.currentContext;
    if (targetContext == null || !targetContext.mounted) return;
    try {
      ScaffoldMessenger.of(targetContext).hideCurrentSnackBar();
      ScaffoldMessenger.of(targetContext).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: backgroundColor ?? Colors.blueGrey,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {}
  }

  /// Triggers opening the relay gate with auto-close after [pulseDelaySeconds] (default 2 seconds).
  /// Sends A0 01 01 A2 (open), waits pulseDelaySeconds, then sends A0 01 00 A1 (close).
  /// This operation runs non-blocking over the persistent Bluetooth RFCOMM connection (instant < 10ms).
  /// The connection stays open so the blue LED remains ON.
  Future<bool> triggerOpenGate({
    BuildContext? context,
    bool showToast = false,
    int pulseDelaySeconds = 2,
  }) async {
    if (_isRequestInProgress) {
      developer.log(
        'triggerOpenGate: Request already in progress, ignoring duplicate tap',
        name: 'BluetoothRelayService',
      );
      if (showToast) {
        _showToast(
          'Barrier operation in progress, please wait...',
          backgroundColor: Colors.orange,
        );
      }
      return false;
    }

    _isRequestInProgress = true;
    try {
      final savedDevice = await getSavedDevice();
      if (savedDevice == null || savedDevice.address.isEmpty) {
        developer.log(
          'triggerOpenGate: No relay device configured in settings',
          name: 'BluetoothRelayService',
        );
        if (showToast) {
          _showToast(
            'Please configure Barrier Relay in Menu > Barrier Control',
            backgroundColor: Colors.orange,
          );
        }
        return false;
      }

      developer.log(
        'Sending open command to persistent relay: ${savedDevice.name} (${savedDevice.address}) with ${pulseDelaySeconds}s auto-close',
        name: 'BluetoothRelayService',
      );

      final bool? success = await _channel.invokeMethod<bool>('openRelay', {
        'macAddress': savedDevice.address,
        'pulseDelayMs': pulseDelaySeconds * 1000,
      });

      if (success == true) {
        _connectionStateNotifier.value = RelayConnectionState.connected;
        developer.log(
          'Barrier opened and auto-closed successfully (connection kept open)',
          name: 'BluetoothRelayService',
        );
        if (showToast) {
          _showToast(
            'Barrier Gate Opened (Auto-Close ${pulseDelaySeconds}s)',
            backgroundColor: Colors.green,
          );
        }
        return true;
      }
      return false;
    } on PlatformException catch (e) {
      developer.log(
        'PlatformException in triggerOpenGate: ${e.code} - ${e.message}',
        name: 'BluetoothRelayService',
      );
      if (showToast) {
        _showToast(
          'Barrier error: ${e.message ?? e.code}',
          backgroundColor: Colors.redAccent,
        );
      }
      return false;
    } catch (e) {
      developer.log(
        'Error triggering open relay: $e',
        name: 'BluetoothRelayService',
      );
      if (showToast) {
        _showToast(
          'Barrier error: $e',
          backgroundColor: Colors.redAccent,
        );
      }
      return false;
    } finally {
      _isRequestInProgress = false;
    }
  }

  /// Triggers closing the relay gate immediately (sends A0 01 00 A1) and keeps connection open.
  Future<bool> triggerCloseGate({
    BuildContext? context,
    bool showToast = false,
  }) async {
    if (_isRequestInProgress) {
      return false;
    }
    _isRequestInProgress = true;
    try {
      final savedDevice = await getSavedDevice();
      if (savedDevice == null || savedDevice.address.isEmpty) {
        return false;
      }

      final bool? success = await _channel.invokeMethod<bool>('closeRelay', {
        'macAddress': savedDevice.address,
      });

      if (success == true && showToast) {
        _showToast(
          'Barrier Gate Closed',
          backgroundColor: Colors.green,
        );
      }
      return success == true;
    } catch (e) {
      developer.log('Error triggering close relay: $e', name: 'BluetoothRelayService');
      return false;
    } finally {
      _isRequestInProgress = false;
    }
  }
}
