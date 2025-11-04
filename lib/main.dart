import 'package:flutter/material.dart';
import 'package:animations/animations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:pdf/widgets.dart' as pw;
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:pdf/widgets.dart' as pw;

// Simple config loader
class AppConfig {
  static String get apiBaseUrl => dotenv.env['API_BASE_URL']?.trim() ?? 'http://localhost:8080';
}

// Basic REST client to talk to Spring Boot
class AttendanceApiClient {
  AttendanceApiClient({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('${AppConfig.apiBaseUrl}$path').replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> submitManualEntry({
    required String fullName,
    required String phoneNumber,
    required String location,
    required String reason,
  }) async {
    final response = await _client.post(
      _uri('/api/attendance/manual'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'fullName': fullName,
        'phoneNumber': phoneNumber,
        'location': location,
        'reason': reason,
      }),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Manual entry failed (${response.statusCode})');
  }

  // Placeholder for when you wire the real fingerprint pipeline.
  Future<Map<String, dynamic>> simulateFingerprintMatch() async {
    await Future.delayed(const Duration(milliseconds: 900));
    return {
      'matched': true,
      'fullName': 'Jane Doe',
      'phoneNumber': '+255 712 000 111',
      'location': 'Kivunge',
      'status': 'check-in',
      'timestamp': DateTime.now().toIso8601String(),
    };
  }

  Future<Map<String, dynamic>> signOff({required String phoneNumber}) async {
    // Replace with POST /api/attendance/signoff
    await Future.delayed(const Duration(milliseconds: 500));
    return {
      'phoneNumber': phoneNumber,
      'status': 'sign-off',
      'timestamp': DateTime.now().toIso8601String(),
    };
  }

  Future<List<Map<String, dynamic>>> fetchDailyAttendance({required DateTime date}) async {
    // Replace with GET /api/attendance?date=YYYY-MM-DD
    await Future.delayed(const Duration(milliseconds: 600));
    final dayStr = date.toIso8601String().split('T').first;
    return [
      {
        'fullName': 'Jane Doe',
        'phoneNumber': '+255 712 000 111',
        'location': 'Dar es Salaam',
        'status': 'check-in',
        'timestamp': '${dayStr}T08:05:00.000Z',
      },
      {
        'fullName': 'John Smith',
        'phoneNumber': '+255 713 222 333',
        'location': 'Mwera',
        'status': 'sign-off',
        'timestamp': '${dayStr}T16:45:00.000Z',
      },
      {
        'fullName': 'Amara K',
        'phoneNumber': '+255 714 444 555',
        'location': 'Kwerekwe',
        'status': 'check-in',
        'timestamp': '${dayStr}T08:20:00.000Z',
      },
    ];
  }
}

enum AppStage { idle, scanning, matched, manual, error }

class AttendeeInfo {
  const AttendeeInfo({
    required this.fullName,
    required this.phoneNumber,
    required this.location,
    required this.statusText,
    required this.timestamp,
  });

  final String fullName;
  final String phoneNumber;
  final String location;
  final String statusText; // e.g., check-in / check-out
  final DateTime timestamp;
}

class AttendanceRecord {
  AttendanceRecord({
    required this.fullName,
    required this.phoneNumber,
    required this.location,
    required this.statusText,
    required this.timestamp,
  });

  final String fullName;
  final String phoneNumber;
  final String location;
  final String statusText;
  final DateTime timestamp;
}

class AppController extends ChangeNotifier {
  AppController(this._apiClient);

  final AttendanceApiClient _apiClient;
  AppStage _stage = AppStage.idle;
  AttendeeInfo? _attendee;
  String? _error;
  int _tabIndex = 0; // 0 = Kiosk, 1 = Admin
  bool _adminAuthenticated = false;

  // Admin data
  bool _adminLoading = false;
  DateTime _adminDate = DateTime.now();
  List<AttendanceRecord> _adminRecords = const [];

  AppStage get stage => _stage;
  AttendeeInfo? get attendee => _attendee;
  String? get error => _error;
  int get tabIndex => _tabIndex;
  bool get adminAuthenticated => _adminAuthenticated;
  bool get adminLoading => _adminLoading;
  DateTime get adminDate => _adminDate;
  List<AttendanceRecord> get adminRecords => _adminRecords;

  void _setStage(AppStage s) {
    _stage = s;
    notifyListeners();
  }

  Future<void> startScanning() async {
    _error = null;
    _attendee = null;
    _setStage(AppStage.scanning);
    try {
      final result = await _apiClient.simulateFingerprintMatch();
      if (result['matched'] == true) {
        _attendee = AttendeeInfo(
          fullName: result['fullName'] as String,
          phoneNumber: result['phoneNumber'] as String,
          location: result['location'] as String,
          statusText: result['status'] as String,
          timestamp: DateTime.parse(result['timestamp'] as String),
        );
        _setStage(AppStage.matched);
      } else {
        _error = 'No match found';
        _setStage(AppStage.error);
      }
    } catch (e) {
      _error = 'Scan failed: $e';
      _setStage(AppStage.error);
    }
  }

  void openManual() {
    _error = null;
    _attendee = null;
    _setStage(AppStage.manual);
  }

  Future<void> signOff() async {
    if (_attendee == null) return;
    try {
      final res = await _apiClient.signOff(phoneNumber: _attendee!.phoneNumber);
      _attendee = AttendeeInfo(
        fullName: _attendee!.fullName,
        phoneNumber: _attendee!.phoneNumber,
        location: _attendee!.location,
        statusText: (res['status'] as String?) ?? 'sign-off',
        timestamp: DateTime.tryParse(res['timestamp'] as String? ?? '') ?? DateTime.now(),
      );
      _setStage(AppStage.matched);
    } catch (e) {
      _error = 'Sign off failed: $e';
      _setStage(AppStage.error);
    }
  }

  Future<void> submitManual({
    required String fullName,
    required String phoneNumber,
    required String location,
    required String reason,
  }) async {
    _error = null;
    try {
      final result = await _apiClient.submitManualEntry(
        fullName: fullName,
        phoneNumber: phoneNumber,
        location: location,
        reason: reason,
      );
      _attendee = AttendeeInfo(
        fullName: fullName,
        phoneNumber: phoneNumber,
        location: (result['location'] as String?) ?? '—',
        statusText: (result['status'] as String?) ?? 'manual-entry',
        timestamp: DateTime.tryParse(result['timestamp'] as String? ?? '') ?? DateTime.now(),
      );
      _setStage(AppStage.matched);
    } catch (e) {
      _error = 'Manual record failed: $e';
      _setStage(AppStage.error);
    }
  }

  void resetToIdle() {
    _error = null;
    _attendee = null;
    _setStage(AppStage.idle);
  }

  void setTab(int index) {
    _tabIndex = index;
    notifyListeners();
  }

  void setAdminAuthenticated(bool v) {
    _adminAuthenticated = v;
    notifyListeners();
  }

  Future<void> setAdminDate(DateTime date) async {
    _adminDate = DateTime(date.year, date.month, date.day);
    notifyListeners();
    await loadAdminRecords();
  }

  Future<void> loadAdminRecords() async {
    _adminLoading = true;
    notifyListeners();
    try {
      final data = await _apiClient.fetchDailyAttendance(date: _adminDate);
      _adminRecords = data
          .map((e) => AttendanceRecord(
                fullName: e['fullName'] as String,
                phoneNumber: e['phoneNumber'] as String,
                location: e['location'] as String,
                statusText: e['status'] as String,
                timestamp: DateTime.tryParse(e['timestamp'] as String? ?? '') ?? DateTime.now(),
              ))
          .toList();
    } catch (e) {
      _error = 'Failed to load attendance: $e';
    } finally {
      _adminLoading = false;
      notifyListeners();
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env', isOptional: true);
  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1A73E8)),
      textTheme: GoogleFonts.interTextTheme(Theme.of(context).textTheme),
      useMaterial3: true,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Office Visitors Attendance',
      theme: theme,
      home: _Root(),
    );
  }
}

class _Root extends StatefulWidget {
  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late final AppController controller;
  bool _splashVisible = true;

  @override
  void initState() {
    super.initState();
    controller = AppController(AttendanceApiClient())
      ..addListener(_onChange)
      ..loadAdminRecords();
    // Show splash first, then reveal home after a short delay
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _splashVisible = false);
    });
  }

  @override
  void dispose() {
    controller.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() => setState(() {});

  // Removed dialog-based splash; using in-app full-screen gate instead

  Future<bool?> _showAdminAuth(BuildContext context) async {
    final userController = TextEditingController();
    final passController = TextEditingController();
    String? errorText;
    bool? loginOk = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: StatefulBuilder(builder: (ctx, setState) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Admin Login', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                    TextField(autofocus: true, controller: userController, decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: passController, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()), obscureText: true, onSubmitted: (_) {}),
                    if (errorText != null) ...[
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerLeft, child: Text(errorText!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)))
                    ],
                    const SizedBox(height: 16),
                    Row(children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('Cancel'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () {
                          final u = userController.text.trim();
                          final p = passController.text.trim();
                          if (u.isEmpty || p.isEmpty) {
                            setState(() => errorText = 'Please enter both username and password');
                            return;
                          }
                          if (u == 'Ramah' && p == 'Ramah5656') {
                            Navigator.of(ctx).pop(true);
                          } else {
                            setState(() => errorText = 'Incorrect credentials');
                          }
                        },
                        child: const Text('Login'),
                      )
                    ])
                  ],
                ),
              );
            }),
          ),
        );
      },
    );
    if (loginOk != true) return false;

    final otpController = TextEditingController();
    String? otpError;
    final otpOk = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: StatefulBuilder(builder: (ctx, setState) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Enter OTP', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text('A one-time code has been sent to your email.', style: Theme.of(ctx).textTheme.bodyMedium),
                    const SizedBox(height: 16),
                    TextField(autofocus: true, controller: otpController, decoration: const InputDecoration(labelText: 'OTP', border: OutlineInputBorder())),
                    if (otpError != null) ...[
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerLeft, child: Text(otpError!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)))
                    ],
                    const SizedBox(height: 16),
                    Row(children: [
                      const Spacer(),
                      FilledButton(
                        onPressed: () {
                          final code = otpController.text.trim();
                          if (code.isEmpty) {
                            setState(() => otpError = 'Please enter the OTP');
                            return;
                          }
                          if (code == '5656') {
                            Navigator.of(ctx).pop(true);
                          } else {
                            setState(() => otpError = 'Invalid OTP');
                          }
                        },
                        child: const Text('Verify'),
                      )
                    ])
                  ],
                ),
              );
            }),
          ),
        );
      },
    );
    return otpOk;
  }

  @override
  Widget build(BuildContext context) {
    final now = TimeOfDay.now();
    if (_splashVisible) {
      return Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.fingerprint, size: 96, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text('ZRCP Guests Bio-Attendance System', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text('Developed by Nyota Tech Hub', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.outline)),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.keyS): const ActivateIntent(), // Start Scan
        LogicalKeySet(LogicalKeyboardKey.keyM): const NextFocusIntent(),  // Manual
        LogicalKeySet(LogicalKeyboardKey.escape): const DismissIntent(),   // Home
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            controller.startScanning();
            return null;
          }),
          NextFocusIntent: CallbackAction<NextFocusIntent>(onInvoke: (_) {
            controller.openManual();
            return null;
          }),
          DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) {
            controller.resetToIdle();
            return null;
          }),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Theme.of(context).colorScheme.surface,
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Office Visitors Attendance',
                                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 16),
                            IntrinsicWidth(
                              child: SizedBox(
                                height: 40,
                                child: SegmentedButton<int>(
                                  segments: const [
                                    ButtonSegment(value: 0, label: Text('Kiosk'), icon: Icon(Icons.fingerprint)),
                                    ButtonSegment(value: 1, label: Text('Admin'), icon: Icon(Icons.dashboard_outlined)),
                                  ],
                                  selected: {controller.tabIndex},
                                  onSelectionChanged: (s) async {
                                    final target = s.first;
                                    if (target == 1 && !controller.adminAuthenticated) {
                                      final ok = await _showAdminAuth(context);
                                      if (ok == true) {
                                        controller.setAdminAuthenticated(true);
                                        controller.setTab(1);
                                      } else {
                                        controller.setTab(0);
                                      }
                                    } else {
                                      controller.setTab(target);
                                    }
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Row(children: [
                              Icon(Icons.cloud, size: 18, color: Theme.of(context).colorScheme.primary),
                              const SizedBox(width: 8),
                              Text(AppConfig.apiBaseUrl, style: Theme.of(context).textTheme.bodySmall),
                            ]),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Expanded(
                          child: PageTransitionSwitcher(
                            duration: const Duration(milliseconds: 350),
                            transitionBuilder: (child, animation, secondaryAnimation) =>
                                SharedAxisTransition(transitionType: SharedAxisTransitionType.scaled, animation: animation, secondaryAnimation: secondaryAnimation, child: child),
                            child: controller.tabIndex == 0
                                ? switch (controller.stage) {
                                    AppStage.idle => _IdleView(onScan: controller.startScanning, onManual: controller.openManual),
                                    AppStage.scanning => const _ScanningView(),
                                    AppStage.matched => _MatchedView(attendee: controller.attendee!, onDone: controller.resetToIdle, onSignOff: controller.signOff),
                                    AppStage.manual => _ManualForm(onCancel: controller.resetToIdle, onSubmit: controller.submitManual),
                                    AppStage.error => _ErrorView(message: controller.error ?? 'Something went wrong', onRetry: controller.startScanning, onHome: controller.resetToIdle),
                                  }
                                : _AdminPanel(controller: controller),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Local time: ${now.format(context)}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.outline),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IdleView extends StatelessWidget {
  const _IdleView({required this.onScan, required this.onManual});
  final VoidCallback onScan;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.fingerprint, size: 160, color: cs.primary),
        const SizedBox(height: 16),
        Text('Place your finger on the scanner', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('Or use manual entry if unavailable', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.outline)),
        const SizedBox(height: 32),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
          FilledButton.icon(onPressed: onScan, icon: const Icon(Icons.play_arrow), label: const Text('Start Scan')),
          OutlinedButton.icon(onPressed: onManual, icon: const Icon(Icons.edit), label: const Text('Manual Entry')),
        ]),
      ],
    );
  }
}

class _ScanningView extends StatelessWidget {
  const _ScanningView();
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 140,
          height: 140,
          child: CircularProgressIndicator(strokeWidth: 8, color: cs.primary),
        ),
        const SizedBox(height: 24),
        Text('Scanning...', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('Hold steady for a moment', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.outline)),
      ],
    );
  }
}

class _MatchedView extends StatelessWidget {
  const _MatchedView({required this.attendee, required this.onDone, required this.onSignOff});
  final AttendeeInfo attendee;
  final VoidCallback onDone;
  final VoidCallback onSignOff;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.verified, size: 120, color: cs.tertiary),
        const SizedBox(height: 16),
        Text('Welcome, ${attendee.fullName}', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('${attendee.phoneNumber} • ${attendee.location}', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.outline)),
        const SizedBox(height: 16),
        Chip(label: Text(attendee.statusText.toUpperCase()), backgroundColor: cs.primaryContainer),
        const SizedBox(height: 24),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
          if (attendee.statusText.toLowerCase() == 'check-in')
            FilledButton.icon(onPressed: onSignOff, icon: const Icon(Icons.logout), label: const Text('Sign Off')),
          OutlinedButton.icon(onPressed: onDone, icon: const Icon(Icons.home), label: const Text('Done')),
        ]),
      ],
    );
  }
}

class _ManualForm extends StatefulWidget {
  const _ManualForm({required this.onCancel, required this.onSubmit});
  final VoidCallback onCancel;
  final Future<void> Function({required String fullName, required String phoneNumber, required String location, required String reason}) onSubmit;
  @override
  State<_ManualForm> createState() => _ManualFormState();
}

class _ManualFormState extends State<_ManualForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _locationController = TextEditingController();
  final _reasonController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      await widget.onSubmit(
        fullName: _nameController.text.trim(),
        phoneNumber: _phoneController.text.trim(),
        location: _locationController.text.trim(),
        reason: _reasonController.text.trim(),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Card(
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Manual Entry', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: 'Full name', border: OutlineInputBorder()),
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phoneController,
                    decoration: const InputDecoration(labelText: 'Phone number', border: OutlineInputBorder()),
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _locationController,
                    decoration: const InputDecoration(labelText: 'Location (where guest came from)', border: OutlineInputBorder()),
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _reasonController,
                    decoration: const InputDecoration(labelText: 'Reason / Note', border: OutlineInputBorder()),
                    minLines: 2,
                    maxLines: 3,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      OutlinedButton.icon(onPressed: _submitting ? null : widget.onCancel, icon: const Icon(Icons.close), label: const Text('Cancel')),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: _submitting ? null : _handleSubmit,
                        icon: _submitting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
                        label: const Text('Submit'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry, required this.onHome});
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.error_outline, size: 120, color: cs.error),
        const SizedBox(height: 16),
        Text('Oops', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(height: 24),
        Wrap(spacing: 12, children: [
          FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Retry Scan')),
          OutlinedButton.icon(onPressed: onHome, icon: const Icon(Icons.home), label: const Text('Home')),
        ]),
      ],
    );
  }
}

class _AdminPanel extends StatelessWidget {
  const _AdminPanel({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final dateText = '${controller.adminDate.year}-${controller.adminDate.month.toString().padLeft(2, '0')}-${controller.adminDate.day.toString().padLeft(2, '0')}';
    final records = controller.adminRecords;
    final total = records.length;
    final checkins = records.where((r) => r.statusText.toLowerCase() == 'check-in').length;
    final signoffs = records.where((r) => r.statusText.toLowerCase() == 'sign-off').length;
    final uniques = records.map((r) => r.phoneNumber).toSet().length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            FilledButton.tonalIcon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: controller.adminDate,
                  firstDate: DateTime(2020, 1, 1),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) {
                  await controller.setAdminDate(picked);
                }
              },
              icon: const Icon(Icons.calendar_today),
              label: Text(dateText),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              onPressed: controller.adminLoading ? null : () => controller.loadAdminRecords(),
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _showExportDialog(context, controller),
              icon: const Icon(Icons.file_download),
              label: const Text('Export'),
            ),
            const Spacer(),
            if (controller.adminLoading) const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 12, children: [
          _StatCard(title: 'Total Visitors', value: total.toString(), icon: Icons.groups),
          _StatCard(title: 'Check-ins', value: checkins.toString(), icon: Icons.login),
          _StatCard(title: 'Sign-offs', value: signoffs.toString(), icon: Icons.logout),
        ]),
        const SizedBox(height: 16),
        Expanded(
          child: Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SingleChildScrollView(
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Time')),
                    DataColumn(label: Text('Guest')),
                    DataColumn(label: Text('Phone')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Location')),
                  ],
                  rows: records
                      .map(
                        (r) => DataRow(cells: [
                          DataCell(Text(TimeOfDay.fromDateTime(r.timestamp).format(context))),
                          DataCell(Text(r.fullName)),
                          DataCell(Text(r.phoneNumber)),
                          DataCell(Chip(label: Text(r.statusText.toUpperCase()))),
                          DataCell(Text(r.location)),
                        ]),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showExportDialog(BuildContext context, AppController controller) async {
    DateTimeRange? range;
    bool today = true;
    String format = 'pdf'; // 'pdf' or 'csv'
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: StatefulBuilder(builder: (ctx, setState) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Export Attendance', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                    Row(children: [
                      Radio<bool>(value: true, groupValue: today, onChanged: (v) => setState(() => today = v ?? true)),
                      const Text('Today'),
                      const SizedBox(width: 16),
                      Radio<bool>(value: false, groupValue: today, onChanged: (v) => setState(() => today = v ?? false)),
                      const Text('Date range'),
                      const Spacer(),
                      if (!today)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDateRangePicker(
                              context: ctx,
                              firstDate: DateTime(2020, 1, 1),
                              lastDate: DateTime(now.year + 1),
                              initialDateRange: range,
                            );
                            if (picked != null) setState(() => range = picked);
                          },
                          icon: const Icon(Icons.date_range),
                          label: Text(range == null ? 'Pick range' : '${range!.start.toString().split(' ').first} → ${range!.end.toString().split(' ').first}'),
                        ),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      ChoiceChip(
                        label: const Text('PDF'),
                        selected: format == 'pdf',
                        onSelected: (_) => setState(() => format = 'pdf'),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Excel (CSV)'),
                        selected: format == 'csv',
                        onSelected: (_) => setState(() => format = 'csv'),
                      ),
                      const Spacer(),
                      TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          final start = today ? controller.adminDate : (range?.start ?? controller.adminDate);
                          final end = today ? controller.adminDate : (range?.end ?? controller.adminDate);
                          Navigator.of(ctx).pop();
                          await _exportData(context, controller, start, end, format);
                        },
                        icon: const Icon(Icons.file_download),
                        label: const Text('Export'),
                      ),
                    ]),
                  ],
                ),
              );
            }),
          ),
        );
      },
    );
  }

  Future<void> _exportData(BuildContext context, AppController controller, DateTime start, DateTime end, String format) async {
    // Collect data across date range
    final List<AttendanceRecord> rows = [];
    DateTime d = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    while (!d.isAfter(last)) {
      final dayData = await controller._apiClient.fetchDailyAttendance(date: d);
      rows.addAll(dayData.map((e) => AttendanceRecord(
            fullName: e['fullName'] as String,
            phoneNumber: e['phoneNumber'] as String,
            location: e['location'] as String,
            statusText: e['status'] as String,
            timestamp: DateTime.tryParse(e['timestamp'] as String? ?? '') ?? d,
          )));
      d = d.add(const Duration(days: 1));
    }

    if (format == 'csv') {
      final csv = StringBuffer();
      csv.writeln('Date,Time,Full Name,Phone,Status,Location');
      for (final r in rows) {
        final date = r.timestamp.toIso8601String().split('T').first;
        final time = TimeOfDay.fromDateTime(r.timestamp).format(context);
        csv.writeln('$date,$time,${r.fullName},${r.phoneNumber},${r.statusText},${r.location}');
      }
      final loc = await getSaveLocation(suggestedName: 'attendance_${start.toString().split(' ').first}_to_${end.toString().split(' ').first}.csv');
      if (loc != null) {
        final file = File(loc.path);
        await file.writeAsString(csv.toString());
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV exported')));
      }
    } else {
      final doc = pw.Document();
      final bool singleDay = start.year == end.year && start.month == end.month && start.day == end.day;
      final String titleText = singleDay
          ? 'Visitors Record for ${start.toString().split(' ').first}'
          : 'Visitors Record from ${start.toString().split(' ').first} to  ${end.toString().split(' ').first}';
      doc.addPage(
        pw.MultiPage(
          build: (pw.Context _) => [
            pw.Text(titleText, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 12),
            pw.Table.fromTextArray(
              headers: ['Date', 'Time', 'Full Name', 'Phone', 'Status', 'Location'],
              data: rows.map((r) {
                final date = r.timestamp.toIso8601String().split('T').first;
                final hh = r.timestamp.hour.toString().padLeft(2, '0');
                final mm = r.timestamp.minute.toString().padLeft(2, '0');
                final time = '$hh:$mm';
                return [date, time, r.fullName, r.phoneNumber, r.statusText, r.location];
              }).toList(),
            ),
          ],
        ),
      );
      final bytes = await doc.save();
      final loc = await getSaveLocation(suggestedName: 'attendance_${start.toString().split(' ').first}_to_${end.toString().split(' ').first}.pdf');
      if (loc != null) {
        final file = File(loc.path);
        await file.writeAsBytes(bytes);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF exported')));
      }
    }
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.title, required this.value, required this.icon});
  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 220,
      child: Card(
        elevation: 0,
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              CircleAvatar(backgroundColor: cs.primaryContainer, child: Icon(icon, color: cs.onPrimaryContainer)),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cs.outline)),
                  Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
