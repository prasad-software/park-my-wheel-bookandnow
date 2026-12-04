import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:mywheels/config/colorcode.dart';
import 'package:mywheels/services/bluetooth_relay_service.dart';

class BarrierSettingsDialog extends StatefulWidget {
  const BarrierSettingsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const BarrierSettingsDialog(),
    );
  }

  @override
  State<BarrierSettingsDialog> createState() => _BarrierSettingsDialogState();
}

class _BarrierSettingsDialogState extends State<BarrierSettingsDialog> {
  final BluetoothRelayService _relayService = BluetoothRelayService();
  List<BluetoothRelayDevice> _pairedDevices = [];
  BluetoothRelayDevice? _selectedDevice;
  bool _isLoading = true;
  bool _isTesting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      try {
        if (await Permission.bluetoothConnect.isDenied) {
          await Permission.bluetoothConnect.request();
        }
      } catch (_) {}

      final saved = await _relayService.getSavedDevice();
      final devices = await _relayService.getPairedDevices();
      await _relayService.checkRelayStatus();

      if (mounted) {
        setState(() {
          _pairedDevices = devices;
          if (saved != null) {
            // Find existing in list or use saved
            _selectedDevice = devices.firstWhere(
              (d) => d.address.toLowerCase() == saved.address.toLowerCase(),
              orElse: () => saved,
            );
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _selectAndSaveDevice(BluetoothRelayDevice device) async {
    setState(() {
      _selectedDevice = device;
    });
    await _relayService.saveDevice(device.name, device.address);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved relay: ${device.name}'),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _testBarrier() async {
    if (_selectedDevice == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a paired Bluetooth relay device first'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() {
      _isTesting = true;
    });

    await _relayService.triggerOpenGate(
      context: context,
      showToast: true,
    );

    if (mounted) {
      setState(() {
        _isTesting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ColorUtils.primarycolor();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.settings_remote,
                        color: primaryColor,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Barrier / Gate Control',
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                        ),
                        Text(
                          'Bluetooth Relay Configuration',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Divider(height: 24),

            // Active Connected / Selected Device Badge
            if (_selectedDevice != null) ...[
              ValueListenableBuilder<RelayConnectionState>(
                valueListenable: _relayService.connectionStateNotifier,
                builder: (context, state, _) {
                  final bool isConnected =
                      state == RelayConnectionState.connected;
                  final bool isConnecting =
                      state == RelayConnectionState.connecting;

                  final Color bgColor = isConnected
                      ? Colors.green.shade50
                      : (isConnecting
                          ? Colors.amber.shade50
                          : Colors.grey.shade100);
                  final Color borderColor = isConnected
                      ? Colors.green.shade400
                      : (isConnecting
                          ? Colors.amber.shade400
                          : Colors.grey.shade300);
                  final Color iconColor = isConnected
                      ? Colors.green
                      : (isConnecting
                          ? Colors.amber.shade800
                          : Colors.grey.shade600);
                  final String statusText = isConnected
                      ? 'Connected (Blue LED ON)'
                      : (isConnecting ? 'Connecting...' : 'Disconnected');

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isConnected
                              ? Icons.bluetooth_connected
                              : (isConnecting
                                  ? Icons.bluetooth_searching
                                  : Icons.bluetooth_disabled),
                          color: iconColor,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Active Relay: ${_selectedDevice!.name}',
                                      style: GoogleFonts.poppins(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                        color: Colors.black87,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isConnected
                                          ? Colors.green.shade100
                                          : (isConnecting
                                              ? Colors.amber.shade100
                                              : Colors.grey.shade200),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      statusText,
                                      style: GoogleFonts.poppins(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isConnected
                                            ? Colors.green.shade900
                                            : (isConnecting
                                                ? Colors.amber.shade900
                                                : Colors.black54),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _selectedDevice!.address,
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isConnected)
                          TextButton(
                            onPressed: () async {
                              await _relayService.disconnect();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.redAccent,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'Disconnect',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          TextButton(
                            onPressed: isConnecting
                                ? null
                                : () async {
                                    await _relayService.connect(
                                      macAddress: _selectedDevice!.address,
                                    );
                                  },
                            style: TextButton.styleFrom(
                              foregroundColor: primaryColor,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              isConnecting ? '...' : 'Connect',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
            ],

            Text(
              'Select Paired Bluetooth Device',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 8),

            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_errorMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Error loading devices: $_errorMessage',
                  style: GoogleFonts.poppins(color: Colors.red.shade700, fontSize: 13),
                ),
              )
            else if (_pairedDevices.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.bluetooth_searching,
                        color: Colors.orange, size: 36),
                    const SizedBox(height: 8),
                    Text(
                      'No paired Bluetooth devices found.',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Colors.orange.shade900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Please open Android Settings > Bluetooth, pair the relay device (e.g. BT04, SPP-C, JDY-30), then return here and refresh.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _loadData,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Refresh Devices'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.white,
                      ),
                    )
                  ],
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _pairedDevices.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final device = _pairedDevices[index];
                    final isSelected = _selectedDevice?.address.toLowerCase() ==
                        device.address.toLowerCase();

                    return ListTile(
                      dense: true,
                      leading: Icon(
                        isSelected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: isSelected ? primaryColor : Colors.grey,
                      ),
                      title: Text(
                        device.name,
                        style: GoogleFonts.poppins(
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        device.address,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      trailing: isSelected
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.green.shade100,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Selected',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.green.shade800,
                                ),
                              ),
                            )
                          : null,
                      onTap: () => _selectAndSaveDevice(device),
                    );
                  },
                ),
              ),

            const SizedBox(height: 16),

            // Action Buttons: Refresh & Test
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isLoading ? null : _loadData,
                    icon: const Icon(Icons.refresh, size: 20),
                    label: Text(
                      'Refresh',
                      style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: primaryColor),
                      foregroundColor: primaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (_isTesting || _selectedDevice == null)
                        ? null
                        : _testBarrier,
                    icon: _isTesting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Icon(Icons.toll, size: 20),
                    label: Text(
                      _isTesting ? 'Opening...' : 'Test Barrier',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

