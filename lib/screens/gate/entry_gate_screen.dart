import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:stile/core/constants/app_constants.dart';
import 'package:stile/core/theme/app_theme.dart';
import 'package:stile/models/attendee_model.dart';
import 'package:stile/providers/gate_provider.dart';
import 'package:stile/services/audio_service.dart';
import 'package:stile/services/firestore_service.dart';
import 'package:stile/services/haptic_service.dart';
import 'package:stile/services/nfc_service.dart';

class EntryGateScreen extends ConsumerStatefulWidget {
  final String eventId;
  const EntryGateScreen({super.key, required this.eventId});

  @override
  ConsumerState<EntryGateScreen> createState() => _EntryGateScreenState();
}

class _EntryGateScreenState extends ConsumerState<EntryGateScreen>
    with SingleTickerProviderStateMixin {
  StreamSubscription? _attendeeCacheSub;
  StreamSubscription<String>? _nfcSub;
  GateScanOutcome? _lastOutcome;
  bool _isProcessing = false;
  Timer? _resetTimer;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  final _manualSearchController = TextEditingController();
  List<AttendeeModel> _manualSearchResults = [];
  bool _showManualFallback = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    // Pre-cache attendees in local offline cache on gate launch
    _attendeeCacheSub = FirestoreService.instance.preCacheAttendees(widget.eventId);
    _startPolling();
  }

  @override
  void dispose() {
    _attendeeCacheSub?.cancel();
    _nfcSub?.cancel();
    NfcService.instance.stopSession();
    _resetTimer?.cancel();
    _pulseController.dispose();
    _manualSearchController.dispose();
    super.dispose();
  }

  void _startPolling() {
    _nfcSub?.cancel();
    _nfcSub = NfcService.instance.startContinuousPolling(
      onUid: _handleUid,
      debounce: AppConstants.nfcDebounce,
      iosAlertMessage: 'Hold wristband near phone',
    );
  }

  Future<void> _handleUid(String uid) async {
    if (_isProcessing) return;
    if (!mounted) return;
    setState(() => _isProcessing = true);

    final gateId = ref.read(gateIdProvider);
    final outcome = await FirestoreService.instance.processEntryGateScan(
      eventId: widget.eventId,
      nfcUid: uid,
      gateId: gateId,
    );

    if (!mounted) return;
    // Trigger visual state change immediately without awaiting audio/haptics
    setState(() {
      _lastOutcome = outcome;
      _isProcessing = false;
    });
    _triggerFeedback(outcome);

    _resetTimer?.cancel();
    _resetTimer = Timer(AppConstants.feedbackDisplayDuration, () {
      if (mounted) setState(() => _lastOutcome = null);
    });
  }

  Future<void> _handleManualCheckIn(AttendeeModel attendee) async {
    setState(() {
      _isProcessing = true;
      _showManualFallback = false;
      _manualSearchResults = [];
      _manualSearchController.clear();
    });
    final gateId = ref.read(gateIdProvider);
    final outcome = await FirestoreService.instance.manualEntryCheckIn(
      eventId: widget.eventId,
      attendeeId: attendee.id,
      gateId: gateId,
    );
    if (!mounted) return;
    // Immediate visual feedback
    setState(() {
      _lastOutcome = outcome;
      _isProcessing = false;
    });
    _triggerFeedback(outcome);
    _resetTimer?.cancel();
    _resetTimer = Timer(AppConstants.feedbackDisplayDuration, () {
      if (mounted) setState(() => _lastOutcome = null);
    });
  }

  Future<void> _triggerFeedback(GateScanOutcome outcome) async {
    switch (outcome.result) {
      case GateTransactionResult.pass:
        await AudioService.instance.playSuccess();
        await HapticService.instance.success();
        break;
      case GateTransactionResult.deniedPassback:
        await AudioService.instance.playError();
        await HapticService.instance.error();
        break;
      case GateTransactionResult.unknownTag:
        await HapticService.instance.tick();
        break;
      default:
        break;
    }
  }

  Color _backgroundColor() {
    if (_lastOutcome == null) return const Color(0xFF121316);
    return switch (_lastOutcome!.result) {
      GateTransactionResult.pass => const Color(0xFF1B5E20),
      GateTransactionResult.deniedPassback => const Color(0xFFB71C1C),
      GateTransactionResult.unknownTag => const Color(0xFF4A3800),
      _ => const Color(0xFF121316),
    };
  }

  @override
  Widget build(BuildContext context) {
    final gateId = ref.watch(gateIdProvider);

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _attendeeCacheSub?.cancel();
          _nfcSub?.cancel();
          NfcService.instance.stopSession().ignore();
        }
      },
      child: Scaffold(
        backgroundColor: _backgroundColor(),
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          color: _backgroundColor(),
          child: SafeArea(
            child: OrientationBuilder(
              builder: (context, orientation) {
                final isLandscape = orientation == Orientation.landscape;
                return Column(
                  children: [
                    _buildHeader(gateId),
                    Expanded(child: _buildMainContent(isLandscape)),
                    if (_showManualFallback) _buildManualFallback(isLandscape),
                    _buildFooter(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(String gateId) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white70),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: Column(
              children: [
                const Text(
                  'ENTRY GATE',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    letterSpacing: 3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  gateId,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.tune, color: Colors.white70),
            onPressed: _showGateSettings,
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent(bool isLandscape) {
    if (_isProcessing) {
      return const Center(
        child: SingleChildScrollView(
          physics: BouncingScrollPhysics(),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 16),
              Text(
                'Processing…',
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ],
          ),
        ),
      );
    }

    Widget content;
    if (_lastOutcome == null) {
      content = _buildIdleState(isLandscape);
    } else {
      content = switch (_lastOutcome!.result) {
        GateTransactionResult.pass => _buildPassState(_lastOutcome!, isLandscape),
        GateTransactionResult.deniedPassback => _buildDeniedState(_lastOutcome!, isLandscape),
        GateTransactionResult.unknownTag => _buildUnknownState(isLandscape),
        _ => _buildIdleState(isLandscape),
      };
    }

    return Center(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: content,
      ),
    );
  }

  Widget _buildIdleState(bool isLandscape) {
    if (isLandscape) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (_, __) => Opacity(
              opacity: _pulseAnimation.value,
              child: const Icon(Icons.nfc, size: 72, color: Colors.white),
            ),
          ),
          const SizedBox(width: 24),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'READY',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Hold wristband near phone',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 14),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (_, __) => Opacity(
            opacity: _pulseAnimation.value,
            child: const Icon(Icons.nfc, size: 120, color: Colors.white),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'READY',
          style: TextStyle(
            color: Colors.white,
            fontSize: 36,
            fontWeight: FontWeight.bold,
            letterSpacing: 6,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Hold wristband near the top of the phone',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 15),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildPassState(GateScanOutcome outcome, bool isLandscape) {
    final a = outcome.attendee!;

    if (isLandscape) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle_rounded, color: Colors.white, size: 72),
          const SizedBox(width: 24),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                a.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _TierBadgeLarge(tier: a.tier),
                  const SizedBox(width: 12),
                  const Text(
                    'ADMITTED ✓',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                DateFormat('HH:mm:ss  —  dd MMM yyyy').format(DateTime.now()),
                style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.check_circle_rounded, color: Colors.white, size: 100),
        const SizedBox(height: 16),
        Text(
          a.name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 36,
            fontWeight: FontWeight.bold,
            height: 1.1,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
        _TierBadgeLarge(tier: a.tier),
        const SizedBox(height: 16),
        const Text(
          'ADMITTED ✓',
          style: TextStyle(
            color: Colors.white,
            fontSize: 22,
            letterSpacing: 4,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          DateFormat('HH:mm:ss  —  dd MMM yyyy').format(DateTime.now()),
          style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildDeniedState(GateScanOutcome outcome, bool isLandscape) {
    final a = outcome.attendee;
    final lastGate = outcome.lastScanGate ?? '—';
    final lastTime = outcome.lastScanTime != null
        ? DateFormat('HH:mm  dd/MM').format(outcome.lastScanTime!)
        : '—';

    if (isLandscape) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cancel_rounded, color: Colors.white, size: 60),
              const SizedBox(height: 6),
              const Text(
                'ALREADY CHECKED IN',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
          const SizedBox(width: 24),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (a != null) ...[
                Text(
                  a.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                _TierBadgeLarge(tier: a.tier),
                const SizedBox(height: 6),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.location_on, color: Colors.white70, size: 14),
                        const SizedBox(width: 4),
                        Text('Last gate: $lastGate', style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.access_time, color: Colors.white70, size: 14),
                        const SizedBox(width: 4),
                        Text('Time: $lastTime', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.cancel_rounded, color: Colors.white, size: 100),
        const SizedBox(height: 16),
        const Text(
          'ALREADY CHECKED IN',
          style: TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
          textAlign: TextAlign.center,
        ),
        if (a != null) ...[
          const SizedBox(height: 10),
          Text(
            a.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          _TierBadgeLarge(tier: a.tier),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          margin: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.location_on, color: Colors.white70, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    'Last checked in at: $lastGate',
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.access_time, color: Colors.white70, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    'Time: $lastTime',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUnknownState(bool isLandscape) {
    if (isLandscape) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.help_outline_rounded, color: Colors.white, size: 60),
          const SizedBox(width: 20),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'UNREGISTERED BAND',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'This wristband has not been paired\nto any attendee in this event.',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.help_outline_rounded, color: Colors.white, size: 100),
        const SizedBox(height: 16),
        const Text(
          'UNREGISTERED BAND',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
        Text(
          'This wristband has not been paired\nto any attendee in this event.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 14),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildManualFallback(bool isLandscape) {
    return Container(
      color: const Color(0xFF1A1A2E),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.person_search, color: Colors.white70, size: 18),
              const SizedBox(width: 6),
              const Text(
                'Manual Check-In',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                onPressed: () => setState(() {
                  _showManualFallback = false;
                  _manualSearchResults = [];
                  _manualSearchController.clear();
                }),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _manualSearchController,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search by name or email…',
              hintStyle: const TextStyle(color: Colors.white38),
              filled: true,
              fillColor: Colors.white12,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              prefixIcon: const Icon(Icons.search, color: Colors.white54),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onChanged: (q) async {
              if (q.trim().length < 2) {
                setState(() => _manualSearchResults = []);
                return;
              }
              final results = await FirestoreService.instance.searchAttendees(
                widget.eventId,
                q,
              );
              if (mounted) setState(() => _manualSearchResults = results);
            },
          ),
          if (_manualSearchResults.isNotEmpty) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: isLandscape ? 110 : 180,
              child: ListView.builder(
                itemCount: _manualSearchResults.length,
                itemBuilder: (ctx, i) {
                  final a = _manualSearchResults[i];
                  return ListTile(
                    dense: true,
                    title: Text(a.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500)),
                    subtitle: Text(a.email, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    trailing: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: AppTheme.passGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      onPressed: () => _handleManualCheckIn(a),
                      child: const Text('Check In', style: TextStyle(fontSize: 12)),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: TextButton.icon(
        icon: Icon(
          _showManualFallback ? Icons.nfc : Icons.keyboard_alt_outlined,
          color: Colors.white54,
          size: 18,
        ),
        label: Text(
          _showManualFallback ? 'Back to NFC Scan' : 'Manual Check-In Fallback',
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
        onPressed: () => setState(() {
          _showManualFallback = !_showManualFallback;
          if (!_showManualFallback) {
            _manualSearchController.clear();
            _manualSearchResults = [];
          }
        }),
      ),
    );
  }

  Future<void> _showGateSettings() async {
    final controller = TextEditingController(text: ref.read(gateIdProvider));
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gate Settings'),
        content: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Gate ID / Name',
              hintText: 'e.g. Main Entrance, Gate A',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final newId = controller.text.trim();
              if (newId.isNotEmpty) {
                ref.read(gateIdProvider.notifier).state = newId;
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

// ── Shared widgets ─────────────────────────────────────────────────────────────

class _TierBadgeLarge extends StatelessWidget {
  final String tier;
  const _TierBadgeLarge({required this.tier});

  Color _color() => switch (tier.toLowerCase()) {
        'vip' => Colors.amber,
        'staff' => Colors.lightBlueAccent,
        'speaker' => Colors.tealAccent,
        _ => Colors.white70,
      };

  @override
  Widget build(BuildContext context) {
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color, width: 2),
      ),
      child: Text(
        tier.toUpperCase(),
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 16,
          letterSpacing: 3,
        ),
      ),
    );
  }
}
