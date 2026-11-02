import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mywheels/config/colorcode.dart';
import 'package:mywheels/services/relay_preferences.dart';
import 'package:mywheels/services/usb_relay_service.dart';

class GateControlDialog extends StatefulWidget {
  const GateControlDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const GateControlDialog(),
    );
  }

  @override
  State<GateControlDialog> createState() => _GateControlDialogState();
}

class _GateControlDialogState extends State<GateControlDialog> {
  bool _isLoading = true;
  bool _isOperating = false;
  bool _isConnected = false;
  bool _hasPermission = false;
  String _deviceName = '';
  String? _statusMessage;
  bool _statusIsError = false;

  bool _autoOpenEntry = true;
  bool _autoOpenExit = true;
  bool _pulseMode = false;
  int _relayChannel = 1;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    setState(() => _isLoading = true);
    final status = await UsbRelayService.getDeviceStatus();
    final autoEntry = await RelayPreferences.isAutoOpenOnEntry();
    final autoExit = await RelayPreferences.isAutoOpenOnExit();
    final pulse = await RelayPreferences.isPulseMode();
    final channel = await RelayPreferences.getRelayChannel();

    if (mounted) {
      setState(() {
        _isConnected = status['connected'] == true;
        _hasPermission = status['hasPermission'] == true;
        _deviceName = status['deviceName']?.toString() ?? 'LCUS USB Relay';
        _autoOpenEntry = autoEntry;
        _autoOpenExit = autoExit;
        _pulseMode = pulse;
        _relayChannel = channel;
        _isLoading = false;
      });
    }
  }

  Future<void> _triggerOpen() async {
    setState(() {
      _isOperating = true;
      _statusMessage = null;
    });

    final Map<String, dynamic> result;
    if (_pulseMode) {
      result = await UsbRelayService.pulseGate(channel: _relayChannel);
    } else {
      result = await UsbRelayService.openGate(channel: _relayChannel);
    }

    if (mounted) {
      setState(() {
        _isOperating = false;
        final success = result['success'] == true;
        _statusIsError = !success;
        _statusMessage = success
            ? 'Barrier command (A0 01 01 A2) sent!'
            : (result['message']?.toString() ?? 'Command failed');
      });
      // Refresh connection status in case permission changed
      _loadState();
    }
  }

  Future<void> _triggerClose() async {
    setState(() {
      _isOperating = true;
      _statusMessage = null;
    });

    final result = await UsbRelayService.closeGate(channel: _relayChannel);

    if (mounted) {
      setState(() {
        _isOperating = false;
        final success = result['success'] == true;
        _statusIsError = !success;
        _statusMessage = success
            ? 'Close command (A0 01 00 A1) sent!'
            : (result['message']?.toString() ?? 'Command failed');
      });
      _loadState();
    }
  }

  Future<void> _requestUsbPermission() async {
    setState(() => _isOperating = true);
    final res = await UsbRelayService.requestPermission();
    if (mounted) {
      setState(() {
        _isOperating = false;
        _statusMessage = res['message']?.toString();
        _statusIsError = res['success'] != true;
      });
      _loadState();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 16,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: _isLoading
          ? const SizedBox(
              height: 250,
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: ColorUtils.primarycolor().withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.door_sliding_outlined,
                        color: ColorUtils.primarycolor(),
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Boom Barrier / Gate',
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Colors.black87,
                            ),
                          ),
                          Text(
                            'LCUS USB Relay Control',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh, color: Colors.grey),
                      tooltip: 'Refresh Status',
                      onPressed: _loadState,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Connection Status Card
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: _isConnected
                        ? Colors.green.shade50
                        : Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isConnected
                          ? Colors.green.shade200
                          : Colors.amber.shade200,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isConnected ? Icons.check_circle : Icons.usb_off,
                        color: _isConnected ? Colors.green.shade700 : Colors.amber.shade800,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isConnected
                                  ? 'USB Relay Connected'
                                  : 'Relay Not Connected',
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _isConnected
                                    ? Colors.green.shade900
                                    : Colors.amber.shade900,
                              ),
                            ),
                            Text(
                              _isConnected
                                  ? (_hasPermission
                                      ? '$_deviceName (9600 Baud, 8N1)'
                                      : 'Tap to grant USB permission')
                                  : 'Connect USB-OTG relay to device',
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_isConnected && !_hasPermission)
                        TextButton(
                          onPressed: _requestUsbPermission,
                          child: const Text('Allow'),
                        ),
                    ],
                  ),
                ),

                if (_statusMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _statusIsError ? Colors.red.shade50 : Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _statusMessage!,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: _statusIsError ? Colors.red.shade700 : Colors.blue.shade800,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 20),

                // Main Big Open Button
                ElevatedButton.icon(
                  onPressed: _isOperating ? null : _triggerOpen,
                  icon: _isOperating
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.arrow_upward, size: 26),
                  label: Text(
                    'OPEN BARRIER',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 2,
                  ),
                ),

                const SizedBox(height: 10),

                // Close / De-energize button
                OutlinedButton.icon(
                  onPressed: _isOperating ? null : _triggerClose,
                  icon: const Icon(Icons.arrow_downward, size: 20),
                  label: Text(
                    'Close / Reset Relay (A0 01 00 A1)',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.grey.shade800,
                    side: BorderSide(color: Colors.grey.shade400),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),

                // Settings Section
                Text(
                  'Automation Settings',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 6),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    'Auto-open on Entry',
                    style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    'Open barrier when a vehicle booking is created',
                    style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  value: _autoOpenEntry,
                  activeColor: ColorUtils.primarycolor(),
                  onChanged: (val) async {
                    setState(() => _autoOpenEntry = val);
                    await RelayPreferences.setAutoOpenOnEntry(val);
                  },
                ),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    'Auto-open on Exit',
                    style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    'Open barrier on "Print and Exit" or exit checkout',
                    style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  value: _autoOpenExit,
                  activeColor: ColorUtils.primarycolor(),
                  onChanged: (val) async {
                    setState(() => _autoOpenExit = val);
                    await RelayPreferences.setAutoOpenOnExit(val);
                  },
                ),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    'Momentary Pulse Mode',
                    style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    'Send Open, wait 500ms, then Close (Default is Single Open)',
                    style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
                  ),
                  value: _pulseMode,
                  activeColor: ColorUtils.primarycolor(),
                  onChanged: (val) async {
                    setState(() => _pulseMode = val);
                    await RelayPreferences.setPulseMode(val);
                  },
                ),
              ],
            ),
    );
  }
}
