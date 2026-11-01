import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/core/utils/uid_formatter.dart';
import 'package:stile/models/attendee_model.dart';
import 'package:stile/providers/attendee_provider.dart';
import 'package:stile/services/audio_service.dart';
import 'package:stile/services/firestore_service.dart';
import 'package:stile/services/haptic_service.dart';
import 'package:stile/services/nfc_service.dart';

class PairingScreen extends ConsumerStatefulWidget {
  final String eventId;
  const PairingScreen({super.key, required this.eventId});

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  final _searchController = TextEditingController();
  AttendeeModel? _selectedAttendee;
  bool _isScanning = false;
  bool _autoAdvance = true;
  Timer? _autoAdvanceTimer;
  String? _lastError;
  String? _lastSuccessUid;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      ref.read(attendeeSearchQueryProvider.notifier).state = _searchController.text;
    });
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    _searchController.dispose();
    NfcService.instance.stopSession();
    super.dispose();
  }

  Future<void> _startPairingScan() async {
    final attendee = _selectedAttendee;
    if (attendee == null || _isScanning) return;

    _autoAdvanceTimer?.cancel();
    setState(() { _isScanning = true; _lastError = null; });

    final uid = await NfcService.instance.pollOnce(
      iosAlertMessage: 'Hold wristband near phone to pair with ${attendee.name}',
    );

    if (!mounted) return;

    if (uid == null) {
      setState(() { _isScanning = false; _lastError = 'Scan cancelled or timed out.'; });
      return;
    }

    try {
      await FirestoreService.instance.pairWristband(
        eventId: widget.eventId,
        nfcUid: uid,
        attendeeId: attendee.id,
      );
      await AudioService.instance.playPairing();
      await HapticService.instance.pairing();
      if (!mounted) return;
      setState(() {
        _isScanning = false;
        _lastSuccessUid = uid;
      });
      _advanceToNextAttendee();
    } on CollisionException catch (e) {
      if (!mounted) return;
      setState(() => _isScanning = false);
      _showCollisionDialog(uid, e.existingAttendeeId, attendee);
    } catch (e) {
      if (mounted) {
        setState(() { _isScanning = false; _lastError = e.toString(); });
      }
    }
  }

  void _advanceToNextAttendee() {
    final attendees = ref.read(filteredAttendeesProvider(widget.eventId));
    if (_selectedAttendee == null) return;

    if (_autoAdvance) {
      // Find the next attendee who does not yet have a wristband
      final currentIndex = attendees.indexWhere((a) => a.id == _selectedAttendee!.id);
      AttendeeModel? nextAttendee;

      if (currentIndex >= 0) {
        // Search forward from current index
        for (int i = currentIndex + 1; i < attendees.length; i++) {
          if (attendees[i].nfcUid == null && attendees[i].id != _selectedAttendee!.id) {
            nextAttendee = attendees[i];
            break;
          }
        }
        // Wrap around to start if not found forward
        if (nextAttendee == null) {
          for (int i = 0; i < currentIndex; i++) {
            if (attendees[i].nfcUid == null && attendees[i].id != _selectedAttendee!.id) {
              nextAttendee = attendees[i];
              break;
            }
          }
        }
      }

      setState(() => _selectedAttendee = nextAttendee);

      if (nextAttendee != null) {
        _autoAdvanceTimer?.cancel();
        _autoAdvanceTimer = Timer(const Duration(milliseconds: 500), () {
          if (mounted && _selectedAttendee != null && !_isScanning && _autoAdvance) {
            _startPairingScan();
          }
        });
      }
    } else {
      final currentIndex = attendees.indexWhere((a) => a.id == _selectedAttendee!.id);
      if (currentIndex >= 0 && currentIndex + 1 < attendees.length) {
        setState(() => _selectedAttendee = attendees[currentIndex + 1]);
      } else {
        setState(() => _selectedAttendee = null);
      }
    }
  }

  Future<void> _showCollisionDialog(
    String uid,
    String existingAttendeeId,
    AttendeeModel targetAttendee,
  ) async {
    final existingAttendee = await FirestoreService.instance.getAttendee(
      widget.eventId,
      existingAttendeeId,
    );

    if (!mounted) return;

    final overwrite = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning, color: Colors.orange),
            SizedBox(width: 8),
            Text('Wristband Already Assigned'),
          ],
        ),
        content: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('UID: ${UidFormatter.display(uid)}', style: const TextStyle(fontFamily: 'monospace')),
              const SizedBox(height: 8),
              Text(
                'This wristband is currently assigned to:',
                style: TextStyle(color: Colors.grey[400]),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  existingAttendee?.name ?? existingAttendeeId,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 8),
              Text('Reassign to ${targetAttendee.name}?'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Overwrite'),
          ),
        ],
      ),
    );

    if (overwrite == true && mounted) {
      setState(() => _isScanning = true);
      try {
        await FirestoreService.instance.pairWristband(
          eventId: widget.eventId,
          nfcUid: uid,
          attendeeId: targetAttendee.id,
          forceOverwrite: true,
        );
        await AudioService.instance.playPairing();
        await HapticService.instance.pairing();
        if (!mounted) return;
        setState(() {
          _isScanning = false;
          _lastSuccessUid = uid;
        });
        _advanceToNextAttendee();
      } catch (e) {
        if (mounted) setState(() { _isScanning = false; _lastError = e.toString(); });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final attendeesAsync = ref.watch(attendeesStreamProvider(widget.eventId));
    final filteredAttendees = ref.watch(filteredAttendeesProvider(widget.eventId));

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _autoAdvanceTimer?.cancel();
          NfcService.instance.stopSession().ignore();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF121316),
        appBar: AppBar(
        title: const Text('Pair Wristbands'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Auto-Advance',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
                const SizedBox(width: 6),
                Switch.adaptive(
                  value: _autoAdvance,
                  onChanged: (val) {
                    setState(() => _autoAdvance = val);
                    if (!val) {
                      _autoAdvanceTimer?.cancel();
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: OrientationBuilder(
          builder: (context, orientation) {
            final isLandscape = orientation == Orientation.landscape;

            if (isLandscape) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Left Pane: Search, Stats, List
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: [
                        _buildSearchBar(),
                        _buildStatsBar(attendeesAsync),
                        const SizedBox(height: 4),
                        Expanded(
                          child: _buildAttendeeList(attendeesAsync, filteredAttendees),
                        ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  // Right Pane: Active Attendee & Pairing Action
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: _selectedAttendee != null
                            ? _buildScanPanel()
                            : _buildNoSelectionPrompt(),
                      ),
                    ),
                  ),
                ],
              );
            }

            // Portrait layout
            return Column(
              children: [
                _buildSearchBar(),
                _buildStatsBar(attendeesAsync),
                const SizedBox(height: 8),
                if (_selectedAttendee != null) _buildScanPanel(),
                Expanded(
                  child: _buildAttendeeList(attendeesAsync, filteredAttendees),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          hintText: 'Search attendees…',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _searchController.clear();
                    ref.read(attendeeSearchQueryProvider.notifier).state = '';
                  },
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildStatsBar(AsyncValue<List<AttendeeModel>> attendeesAsync) {
    return attendeesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (attendees) {
        final claimed = attendees.where((a) => a.nfcUid != null).length;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.purple.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _StatChip(label: 'Total', value: '${attendees.length}', color: Colors.grey),
              _StatChip(label: 'Paired', value: '$claimed', color: Colors.purple),
              _StatChip(label: 'Remaining', value: '${attendees.length - claimed}', color: Colors.orange),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAttendeeList(
    AsyncValue<List<AttendeeModel>> attendeesAsync,
    List<AttendeeModel> filteredAttendees,
  ) {
    return attendeesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (_) => filteredAttendees.isEmpty
          ? const Center(child: Text('No attendees found'))
          : ListView.builder(
              itemCount: filteredAttendees.length,
              itemBuilder: (ctx, i) {
                final a = filteredAttendees[i];
                final isSelected = _selectedAttendee?.id == a.id;
                final isPaired = a.nfcUid != null;
                return ListTile(
                  selected: isSelected,
                  selectedTileColor: Colors.purple.withValues(alpha: 0.12),
                  leading: CircleAvatar(
                    backgroundColor: isPaired
                        ? Colors.green.withValues(alpha: 0.2)
                        : Colors.grey.withValues(alpha: 0.2),
                    child: Icon(
                      isPaired ? Icons.nfc : Icons.person_outline,
                      color: isPaired ? Colors.green : Colors.grey,
                      size: 20,
                    ),
                  ),
                  title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: Text(a.email, style: const TextStyle(fontSize: 12)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _TierBadge(tier: a.tier),
                      if (isPaired) ...[
                        const SizedBox(width: 8),
                        Text(
                          UidFormatter.display(a.nfcUid!),
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.green[400],
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ],
                  ),
                  onTap: () {
                    _autoAdvanceTimer?.cancel();
                    setState(() {
                      _selectedAttendee = isSelected ? null : a;
                      _lastError = null;
                      _lastSuccessUid = null;
                    });
                  },
                );
              },
            ),
    );
  }

  Widget _buildNoSelectionPrompt() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.touch_app_outlined, size: 48, color: Colors.grey[500]),
          const SizedBox(height: 12),
          const Text(
            'Select an Attendee',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'Choose an attendee from the list to pair a wristband.',
            style: TextStyle(color: Colors.grey[400], fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildScanPanel() {
    final a = _selectedAttendee!;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: themeGradient(),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.purple.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Text(a.email, style: TextStyle(color: Colors.grey[400], fontSize: 12)),
                    const SizedBox(height: 4),
                    _TierBadge(tier: a.tier),
                  ],
                ),
              ),
              if (a.nfcUid != null)
                Column(
                  children: [
                    const Icon(Icons.nfc, color: Colors.green, size: 20),
                    Text(
                      UidFormatter.display(a.nfcUid!),
                      style: TextStyle(fontSize: 9, color: Colors.green[400], fontFamily: 'monospace'),
                    ),
                    Text('Already paired', style: TextStyle(fontSize: 10, color: Colors.green[300])),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_lastError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_lastError!, style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          if (_lastSuccessUid != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    'Paired: ${UidFormatter.display(_lastSuccessUid!)}',
                    style: const TextStyle(color: Colors.green, fontSize: 12),
                  ),
                ],
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: _isScanning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.nfc),
              label: Text(_isScanning ? 'Cancel Scan' : 'Scan Wristband'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _isScanning ? Colors.red[700] : Colors.purple,
                foregroundColor: Colors.white,
              ),
              onPressed: _isScanning
                  ? () {
                      _autoAdvanceTimer?.cancel();
                      NfcService.instance.stopSession();
                      setState(() => _isScanning = false);
                    }
                  : _startPairingScan,
            ),
          ),
        ],
      ),
    );
  }

  LinearGradient themeGradient() {
    return LinearGradient(
      colors: [Colors.purple.withValues(alpha: 0.15), Colors.deepPurple.withValues(alpha: 0.05)],
    );
  }
}

class _TierBadge extends StatelessWidget {
  final String tier;
  const _TierBadge({required this.tier});

  Color _color() => switch (tier.toLowerCase()) {
    'vip' => Colors.amber,
    'staff' => Colors.blue,
    'speaker' => Colors.teal,
    _ => Colors.grey,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: _color().withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _color().withValues(alpha: 0.4)),
      ),
      child: Text(
        tier,
        style: TextStyle(color: _color(), fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _StatChip({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 20)),
        Text(label, style: TextStyle(color: Colors.grey[400], fontSize: 11)),
      ],
    );
  }
}
