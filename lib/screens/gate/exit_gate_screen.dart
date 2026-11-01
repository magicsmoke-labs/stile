import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:stile/core/constants/app_constants.dart';
import 'package:stile/providers/gate_provider.dart';
import 'package:stile/services/audio_service.dart';
import 'package:stile/services/firestore_service.dart';
import 'package:stile/services/haptic_service.dart';
import 'package:stile/services/nfc_service.dart';

class ExitGateScreen extends ConsumerStatefulWidget {
  final String eventId;
  const ExitGateScreen({super.key, required this.eventId});

  @override
  ConsumerState<ExitGateScreen> createState() => _ExitGateScreenState();
}

class _ExitGateScreenState extends ConsumerState<ExitGateScreen>
    with SingleTickerProviderStateMixin {
  StreamSubscription? _attendeeCacheSub;
  StreamSubscription<String>? _nfcSub;
  GateScanOutcome? _lastOutcome;
  bool _isProcessing = false;
  Timer? _resetTimer;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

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
    super.dispose();
  }

  void _startPolling() {
    _nfcSub?.cancel();
    _nfcSub = NfcService.instance.startContinuousPolling(
      onUid: _handleUid,
      debounce: AppConstants.nfcDebounce,
      iosAlertMessage: 'Hold wristband near phone to exit',
    );
  }

  Future<void> _handleUid(String uid) async {
    if (_isProcessing) return;
    if (!mounted) return;
    setState(() => _isProcessing = true);

    final gateId = ref.read(gateIdProvider);
    final outcome = await FirestoreService.instance.processExitGateScan(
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

  Future<void> _triggerFeedback(GateScanOutcome outcome) async {
    switch (outcome.result) {
      case GateTransactionResult.pass:
        await AudioService.instance.playSuccess();
        await HapticService.instance.success();
        break;
      case GateTransactionResult.alreadyOutside:
      case GateTransactionResult.deniedPassback:
        await AudioService.instance.playError();
        await HapticService.instance.error();
        break;
      case GateTransactionResult.unknownTag:
        await HapticService.instance.tick();
        break;
    }
  }

  Color _backgroundColor() {
    if (_lastOutcome == null) return const Color(0xFF121316);
    return switch (_lastOutcome!.result) {
      GateTransactionResult.pass => const Color(0xFF1A237E), // deep blue for exit
      GateTransactionResult.alreadyOutside ||
      GateTransactionResult.deniedPassback => const Color(0xFF7B1FA2), // purple for "not inside"
      GateTransactionResult.unknownTag => const Color(0xFF4A3800),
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
                  'EXIT GATE',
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
        GateTransactionResult.alreadyOutside ||
        GateTransactionResult.deniedPassback =>
          _buildNotInsideState(_lastOutcome!, isLandscape),
        GateTransactionResult.unknownTag => _buildUnknownState(isLandscape),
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
                'READY — EXIT',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 3,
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
          'READY — EXIT',
          style: TextStyle(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.bold,
            letterSpacing: 4,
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
          const Icon(Icons.exit_to_app_rounded, color: Colors.white, size: 72),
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
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.lightBlueAccent, width: 2),
                    ),
                    child: const Text(
                      'EXITED',
                      style: TextStyle(
                        color: Colors.lightBlueAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        letterSpacing: 3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    DateFormat('HH:mm:ss').format(DateTime.now()),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.exit_to_app_rounded, color: Colors.white, size: 100),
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.lightBlueAccent, width: 2),
          ),
          child: const Text(
            'EXITED',
            style: TextStyle(
              color: Colors.lightBlueAccent,
              fontWeight: FontWeight.bold,
              fontSize: 20,
              letterSpacing: 4,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          DateFormat('HH:mm:ss  —  dd MMM yyyy').format(DateTime.now()),
          style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildNotInsideState(GateScanOutcome outcome, bool isLandscape) {
    final a = outcome.attendee;

    if (isLandscape) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.block_rounded, color: Colors.white, size: 60),
          const SizedBox(width: 20),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'NOT INSIDE VENUE',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              if (a != null) ...[
                const SizedBox(height: 4),
                Text(
                  a.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Current status: ${a.status}',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
                ),
              ],
            ],
          ),
        ],
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.block_rounded, color: Colors.white, size: 100),
        const SizedBox(height: 16),
        const Text(
          'NOT INSIDE VENUE',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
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
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            margin: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Current status: ${a.status}',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 14),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildUnknownState(bool isLandscape) {
    if (isLandscape) {
      return const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.help_outline_rounded, color: Colors.white, size: 60),
          SizedBox(width: 20),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'UNREGISTERED BAND',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'This wristband has not been paired\nto any attendee in this event.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ],
      );
    }

    return const Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.help_outline_rounded, color: Colors.white, size: 100),
        SizedBox(height: 16),
        Text(
          'UNREGISTERED BAND',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: 10),
        Text(
          'This wristband has not been paired\nto any attendee in this event.',
          style: TextStyle(color: Colors.white70, fontSize: 14),
          textAlign: TextAlign.center,
        ),
      ],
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
              hintText: 'e.g. Exit A, South Exit',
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
