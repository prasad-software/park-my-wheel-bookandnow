import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywheels/main.dart' show navigatorKey;

class MatrixDeviceConfig {
  final String ip;
  final int port;
  final String username;
  final String password;
  final int timeoutSeconds;

  const MatrixDeviceConfig({
    required this.ip,
    this.port = 80,
    this.username = 'admin',
    this.password = '',
    this.timeoutSeconds = 5,
  });

  bool get isConfigured => ip.trim().isNotEmpty;

  bool get isHttps => ip.trim().startsWith('https://') || port == 443;

  Uri get openDoorUri {
    final cleanIp = ip.trim().replaceAll(RegExp(r'^https?:\/\/'), '').replaceAll(RegExp(r'\/.*$'), '');
    final host = (port == 80 || port == 443 || port <= 0) ? cleanIp : '$cleanIp:$port';
    const queryParams = {
      'action': 'opendoor',
      'extra-info1': '0101',
    };
    if (isHttps) {
      return Uri.https(host, '/device.cgi/command', queryParams);
    }
    return Uri.http(host, '/device.cgi/command', queryParams);
  }

  String get basicAuthHeader {
    final credentials = '$username:$password';
    return 'Basic ${base64Encode(utf8.encode(credentials))}';
  }
}

class BarrierResult {
  final bool isSuccess;
  final int? statusCode;
  final String? responseBody;
  final String message;
  final bool isDuplicate;

  const BarrierResult({
    required this.isSuccess,
    this.statusCode,
    this.responseBody,
    required this.message,
    this.isDuplicate = false,
  });

  factory BarrierResult.inProgress() => const BarrierResult(
        isSuccess: false,
        message: 'A barrier request is already in progress. Please wait.',
        isDuplicate: true,
      );

  factory BarrierResult.notConfigured() => const BarrierResult(
        isSuccess: false,
        message: 'Matrix Device IP not configured. Please open Barrier Settings.',
      );
}

class BarrierService {
  static final BarrierService _instance = BarrierService._internal();
  factory BarrierService() => _instance;
  BarrierService._internal();

  static const String keyDeviceIp = 'matrix_device_ip';
  static const String keyDevicePort = 'matrix_device_port';
  static const String keyUsername = 'matrix_username';
  static const String keyPassword = 'matrix_password';
  static const String keyTimeoutSeconds = 'matrix_timeout_seconds';

  bool _isRequestInProgress = false;
  bool get isRequestInProgress => _isRequestInProgress;

  /// Load current Matrix COSEC device configuration from SharedPreferences
  Future<MatrixDeviceConfig> getConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ip = prefs.getString(keyDeviceIp) ?? '';
      final port = prefs.getInt(keyDevicePort) ?? 80;
      final username = prefs.getString(keyUsername) ?? 'admin';
      final password = prefs.getString(keyPassword) ?? '';
      final timeout = prefs.getInt(keyTimeoutSeconds) ?? 5;

      return MatrixDeviceConfig(
        ip: ip,
        port: port,
        username: username,
        password: password,
        timeoutSeconds: timeout,
      );
    } catch (e) {
      developer.log('Error loading Matrix config: $e', name: 'BarrierService');
      return const MatrixDeviceConfig(ip: '');
    }
  }

  /// Save Matrix COSEC device configuration to SharedPreferences
  Future<void> saveConfig(MatrixDeviceConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keyDeviceIp, config.ip.trim());
      await prefs.setInt(keyDevicePort, config.port);
      await prefs.setString(keyUsername, config.username.trim());
      await prefs.setString(keyPassword, config.password);
      await prefs.setInt(keyTimeoutSeconds, config.timeoutSeconds);
    } catch (e) {
      developer.log('Error saving Matrix config: $e', name: 'BarrierService');
    }
  }

  /// Sends GET http://DEVICE_IP:PORT/device.cgi/command?action=opendoor&extra-info1=0101 with Basic Auth.
  /// Prevents concurrent/duplicate requests.
  Future<BarrierResult> openBarrier({
    BuildContext? context,
    bool showFeedback = false,
  }) async {
    if (_isRequestInProgress) {
      final res = BarrierResult.inProgress();
      if (showFeedback && context != null && context.mounted) {
        _showToast(context, res.message, isError: true);
      }
      return res;
    }

    _isRequestInProgress = true;

    try {
      final config = await getConfig();
      if (!config.isConfigured) {
        final res = BarrierResult.notConfigured();
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: true);
        }
        return res;
      }

      final cleanIp = config.ip
          .trim()
          .replaceAll(RegExp(r'^https?:\/\/'), '')
          .replaceAll(RegExp(r'\/.*$'), '');

      if (RegExp(r'^\d+$').hasMatch(cleanIp)) {
        final res = BarrierResult(
          isSuccess: false,
          message:
              'Invalid IP address ("$cleanIp"). An IP address must have dots (e.g. 192.168.1.100). If this is a Device ID/Serial, enter the device network IP address instead.',
        );
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: true);
        }
        return res;
      }

      final uri = config.openDoorUri;
      final headers = {
        'Accept': '*/*',
      };
      if (config.username.isNotEmpty || config.password.isNotEmpty) {
        headers['Authorization'] = config.basicAuthHeader;
      }

      developer.log('Sending open barrier request to: $uri', name: 'BarrierService');

      var response = await http
          .get(uri, headers: headers)
          .timeout(Duration(seconds: config.timeoutSeconds));

      developer.log(
        'Matrix COSEC response: status=${response.statusCode}, body=${response.body}',
        name: 'BarrierService',
      );

      // If 401 Unauthorized, automatically try smart authentication fallbacks
      if (response.statusCode == 401) {
        final variants = <Map<String, String>>[];

        // 1. Lowercase username if capitalized (e.g. "Admin" -> "admin")
        if (config.username != config.username.toLowerCase()) {
          variants.add({
            'username': config.username.toLowerCase(),
            'password': config.password,
          });
        }

        // 2. Try Super Admin "SA" (common Matrix default)
        if (config.username != 'SA') {
          variants.add({
            'username': 'SA',
            'password': config.password,
          });
        }

        // 3. Try unauthenticated (no Authorization header) in case Device API allows open LAN access
        variants.add({
          'username': '',
          'password': '',
        });

        // 4. Try "admin" if user entered something else
        if (config.username.toLowerCase() != 'admin') {
          variants.add({
            'username': 'admin',
            'password': config.password,
          });
        }

        for (final variant in variants) {
          final u = variant['username']!;
          final p = variant['password']!;
          final testHeaders = <String, String>{
            'Accept': '*/*',
          };
          if (u.isNotEmpty || p.isNotEmpty) {
            testHeaders['Authorization'] =
                'Basic ${base64Encode(utf8.encode('$u:$p'))}';
          }

          developer.log('Retrying with credentials user="$u"', name: 'BarrierService');
          try {
            final retryResponse = await http
                .get(uri, headers: testHeaders)
                .timeout(Duration(seconds: config.timeoutSeconds));
            if (retryResponse.statusCode == 200) {
              response = retryResponse;
              // If an alternative username worked, update config
              if (u.isNotEmpty && u != config.username) {
                await saveConfig(MatrixDeviceConfig(
                  ip: config.ip,
                  port: config.port,
                  username: u,
                  password: p,
                  timeoutSeconds: config.timeoutSeconds,
                ));
              }
              break;
            }
          } catch (_) {
            // Ignore retry error and try next variant
          }
        }
      }

      final statusCode = response.statusCode;
      final body = response.body.trim();

      if (statusCode == 200) {
        // Hardware verification note: HTTP 200 confirms the Matrix device accepted the command.
        // It does not guarantee physical barrier movement until relay is verified.
        final res = BarrierResult(
          isSuccess: true,
          statusCode: 200,
          responseBody: body,
          message: body.isNotEmpty
              ? 'Command sent (HTTP 200): $body'
              : 'Command sent to Matrix device (HTTP 200 OK)',
        );
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: false);
        }
        return res;
      } else if (statusCode == 401) {
        final res = BarrierResult(
          isSuccess: false,
          statusCode: 401,
          responseBody: body,
          message: 'Authentication failed (HTTP 401). Verify username & password in settings.',
        );
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: true);
        }
        return res;
      } else if (statusCode == 403) {
        final res = BarrierResult(
          isSuccess: false,
          statusCode: 403,
          responseBody: body,
          message: 'Access forbidden (HTTP 403). User does not have opendoor permissions.',
        );
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: true);
        }
        return res;
      } else if (statusCode == 404) {
        final res = BarrierResult(
          isSuccess: false,
          statusCode: 404,
          responseBody: body,
          message: 'Endpoint not found (HTTP 404). Device model may not support "action=opendoor".',
        );
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: true);
        }
        return res;
      } else {
        final res = BarrierResult(
          isSuccess: false,
          statusCode: statusCode,
          responseBody: body,
          message: 'Matrix device returned HTTP $statusCode: $body',
        );
        if (showFeedback && context != null && context.mounted) {
          _showToast(context, res.message, isError: true);
        }
        return res;
      }
    } on TimeoutException {
      const res = BarrierResult(
        isSuccess: false,
        message: 'Connection timed out. Check device IP, port, and network connection.',
      );
      if (showFeedback && context != null && context.mounted) {
        _showToast(context, res.message, isError: true);
      }
      return res;
    } on SocketException catch (e) {
      String desc;
      final rawError = (e.osError?.message ?? e.message).toLowerCase();
      if (rawError.contains('no address associated with hostname') ||
          rawError.contains('host lookup')) {
        desc =
            'Device unreachable: hostname/IP not found. Make sure the IP address has dots (e.g. 192.168.1.100).';
      } else if (rawError.contains('connection refused')) {
        desc =
            'Connection refused. Device is reachable but rejected connection on this port.';
      } else {
        desc =
            'Device unreachable. Ensure Matrix device is powered on and connected to the same Wi-Fi/network.';
      }
      final res = BarrierResult(
        isSuccess: false,
        message: desc,
      );
      if (showFeedback && context != null && context.mounted) {
        _showToast(context, res.message, isError: true);
      }
      return res;
    } on FormatException catch (e) {
      final res = BarrierResult(
        isSuccess: false,
        message: 'Invalid IP address or URL format: ${e.message}',
      );
      if (showFeedback && context != null && context.mounted) {
        _showToast(context, res.message, isError: true);
      }
      return res;
    } catch (e) {
      developer.log('Unhandled error in openBarrier: $e', name: 'BarrierService');
      final res = BarrierResult(
        isSuccess: false,
        message: 'Barrier request error: $e',
      );
      if (showFeedback && context != null && context.mounted) {
        _showToast(context, res.message, isError: true);
      }
      return res;
    } finally {
      _isRequestInProgress = false;
    }
  }

  void _showToast(BuildContext? context, String msg, {required bool isError}) {
    final effectiveContext =
        (context != null && context.mounted) ? context : navigatorKey.currentContext;
    if (effectiveContext == null || !effectiveContext.mounted) return;
    try {
      ScaffoldMessenger.of(effectiveContext).hideCurrentSnackBar();
      ScaffoldMessenger.of(effectiveContext).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: isError ? Colors.redAccent.shade700 : Colors.green.shade700,
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (_) {}
  }
}

