import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mywheels/config/colorcode.dart';
import 'package:mywheels/services/barrier_service.dart';

class MatrixBarrierSettingsDialog extends StatefulWidget {
  const MatrixBarrierSettingsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const MatrixBarrierSettingsDialog(),
    );
  }

  @override
  State<MatrixBarrierSettingsDialog> createState() =>
      _MatrixBarrierSettingsDialogState();
}

class _MatrixBarrierSettingsDialogState
    extends State<MatrixBarrierSettingsDialog> {
  final BarrierService _barrierService = BarrierService();
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _ipController;
  late TextEditingController _portController;
  late TextEditingController _userController;
  late TextEditingController _passwordController;

  bool _obscurePassword = true;
  bool _isLoading = true;
  String? _lastResponseText;
  bool? _lastResponseSuccess;
  String? _saveSuccessMessage;

  @override
  void initState() {
    super.initState();
    _ipController = TextEditingController();
    _portController = TextEditingController(text: '80');
    _userController = TextEditingController(text: 'admin');
    _passwordController = TextEditingController();

    _loadConfig();
  }

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final config = await _barrierService.getConfig();
    if (mounted) {
      setState(() {
        _ipController.text = config.ip;
        _portController.text = config.port.toString();
        _userController.text = config.username;
        _passwordController.text = config.password;
        _isLoading = false;
      });
    }
  }

  Future<bool> _saveConfig({bool showFeedback = true}) async {
    if (!_formKey.currentState!.validate()) return false;

    final port = int.tryParse(_portController.text.trim()) ?? 80;
    final config = MatrixDeviceConfig(
      ip: _ipController.text.trim(),
      port: port,
      username: _userController.text.trim(),
      password: _passwordController.text.trim(),
    );

    await _barrierService.saveConfig(config);

    if (showFeedback && mounted) {
      setState(() {
        _saveSuccessMessage = 'Matrix COSEC configuration saved successfully!';
        _lastResponseText = null;
      });

      Fluttertoast.showToast(
        msg: "Matrix COSEC configuration saved successfully!",
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.green.shade700,
        textColor: Colors.white,
        fontSize: 14.0,
      );

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Matrix COSEC configuration saved successfully!'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
    }
    return true;
  }

  Future<void> _testOpenBarrier() async {
    // Save first without showing the save toast so test feedback is clear
    final saved = await _saveConfig(showFeedback: false);
    if (!saved) return;

    setState(() {
      _saveSuccessMessage = null;
      _lastResponseText = null;
      _lastResponseSuccess = null;
    });

    final result = await _barrierService.openBarrier(
      showFeedback: false, // We show detailed feedback in the response box
    );

    if (mounted) {
      if (result.isSuccess) {
        final currentConfig = await _barrierService.getConfig();
        if (mounted && currentConfig.username != _userController.text) {
          _userController.text = currentConfig.username;
        }
      }
      setState(() {
        _lastResponseSuccess = result.isSuccess;
        _lastResponseText = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ColorUtils.primarycolor();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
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
                            Icons.sensor_door,
                            color: primaryColor,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Matrix COSEC Barrier',
                              style: GoogleFonts.poppins(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                            Text(
                              'Device API Configuration',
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

                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else ...[
                  // IP & Port row
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: _ipController,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: 'Device IP Address *',
                            hintText: 'e.g. 192.168.1.100',
                            prefixIcon: const Icon(Icons.lan, size: 20),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                          ),
                          validator: (v) {
                            final text = v?.trim() ?? '';
                            if (text.isEmpty) {
                              return 'Enter Device IP';
                            }
                            if (RegExp(r'^\d+$').hasMatch(text)) {
                              return 'IP must have dots (e.g. 192.168.1.100). Do not enter Device ID.';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 1,
                        child: TextFormField(
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Port',
                            hintText: '80',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Username
                  TextFormField(
                    controller: _userController,
                    textCapitalization: TextCapitalization.none,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Username *',
                      hintText: 'admin',
                      prefixIcon: const Icon(Icons.person, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Enter Username';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  // Password
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock, size: 20),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                          size: 20,
                        ),
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Test Response Display Box
                  if (_lastResponseText != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _lastResponseSuccess == true
                            ? Colors.green.shade50
                            : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _lastResponseSuccess == true
                              ? Colors.green.shade400
                              : Colors.red.shade400,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _lastResponseSuccess == true
                                    ? Icons.check_circle
                                    : Icons.error,
                                color: _lastResponseSuccess == true
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _lastResponseSuccess == true
                                    ? 'API Response (Success)'
                                    : 'API Error',
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: _lastResponseSuccess == true
                                      ? Colors.green.shade900
                                      : Colors.red.shade900,
                                ),
                              ),
                            ],
                          ),
                          if (_lastResponseText != null &&
                              _lastResponseText!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              _lastResponseText!,
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: _lastResponseSuccess == true
                                    ? Colors.green.shade800
                                    : Colors.red.shade800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Save Success Banner
                  if (_saveSuccessMessage != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.green.shade400),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            color: Colors.green.shade700,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _saveSuccessMessage!,
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: Colors.green.shade900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Action Buttons: Save & Test Open Barrier
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _saveConfig(showFeedback: true),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            side: BorderSide(color: primaryColor),
                            foregroundColor: primaryColor,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'Save Config',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: _testOpenBarrier,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            'OPEN BARRIER',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

