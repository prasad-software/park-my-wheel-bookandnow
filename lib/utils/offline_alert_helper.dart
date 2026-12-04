import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class OfflineAlertHelper {
  /// Checks whether the device currently has active internet connectivity.
  static Future<bool> isOnline() async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.isNotEmpty && results.first != ConnectivityResult.none;
    } catch (_) {
      return true;
    }
  }

  /// Checks connectivity. If offline, shows a standardized red SnackBar and modal
  /// AlertDialog notifying the operator that the action is disabled offline, then returns false.
  /// If online, returns true immediately.
  static Future<bool> checkOnlineAndNotify(
    BuildContext context, {
    String actionName = 'perform this action',
    String? title,
    String? message,
  }) async {
    final online = await isOnline();
    if (!online) {
      if (context.mounted) {
        // 1. Show Red Alert SnackBar
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Offline: Cannot $actionName. Connect to internet.',
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            backgroundColor: Colors.red.shade700,
            duration: const Duration(seconds: 4),
          ),
        );

        // 2. Show Modal Alert Dialog
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogCtx) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.wifi_off_rounded,
                      color: Colors.red.shade700,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title ?? 'No Internet Connection',
                      style: GoogleFonts.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: Text(
                message ??
                    'Offline exit is disabled.\n\nPlease connect to the internet (Wi-Fi or Mobile Data) to $actionName.',
                style: GoogleFonts.poppins(fontSize: 14, color: Colors.black87),
              ),
              actions: [
                ElevatedButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'OK',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            );
          },
        );
      }
      return false;
    }
    return true;
  }
}
