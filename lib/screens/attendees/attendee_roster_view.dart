import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:stile/core/constants/app_constants.dart';
import 'package:stile/core/utils/uid_formatter.dart';
import 'package:stile/models/attendee_model.dart';
import 'package:stile/providers/attendee_provider.dart';
import 'package:stile/services/firestore_service.dart';

class AttendeeRosterView extends ConsumerStatefulWidget {
  final String eventId;
  const AttendeeRosterView({super.key, required this.eventId});

  @override
  ConsumerState<AttendeeRosterView> createState() => _AttendeeRosterViewState();
}

class _AttendeeRosterViewState extends ConsumerState<AttendeeRosterView> {
  final _searchController = TextEditingController();
  String _statusFilter = 'ALL';
  String _tierFilter = 'ALL';
  String? _processingAttendeeId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _overrideStatus(AttendeeModel attendee, String targetStatus) async {
    setState(() => _processingAttendeeId = attendee.id);
    try {
      await FirestoreService.instance.updateAttendeeStatus(
        eventId: widget.eventId,
        attendeeId: attendee.id,
        status: targetStatus,
        gateId: 'DESKTOP_ADMIN',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${attendee.name} marked as $targetStatus',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            duration: const Duration(seconds: 2),
            backgroundColor: targetStatus == AppConstants.statusInside
                ? Colors.green[800]
                : Colors.blueGrey[800],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update status: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _processingAttendeeId = null);
    }
  }

  Future<void> _confirmDeleteAttendee(AttendeeModel attendee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        title: const Text('Delete Attendee'),
        content: Text('Are you sure you want to remove ${attendee.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red[800],
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      setState(() => _processingAttendeeId = attendee.id);
      try {
        await FirestoreService.instance.deleteAttendee(widget.eventId, attendee.id);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Attendee deleted'),
              duration: Duration(seconds: 2),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to delete attendee: $e'), backgroundColor: Colors.red),
          );
        }
      } finally {
        if (mounted) setState(() => _processingAttendeeId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final attendeesAsync = ref.watch(attendeesStreamProvider(widget.eventId));

    return attendeesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              color: const Color(0xFF1A1A2E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.3)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sync_problem, color: Colors.redAccent, size: 40),
                    const SizedBox(height: 12),
                    const Text('Unable to Load Attendees', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text('$e', style: TextStyle(color: Colors.grey[400], fontSize: 12), textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry'),
                      onPressed: () => ref.refresh(attendeesStreamProvider(widget.eventId)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      data: (allAttendees) {
        // Collect distinct tiers for filtering
        final tiers = {'ALL', ...allAttendees.map((a) => a.tier.trim()).where((t) => t.isNotEmpty)};

        // Apply filters
        final query = _searchController.text.trim().toLowerCase();
        final filtered = allAttendees.where((a) {
          if (query.isNotEmpty) {
            final matchesQuery = a.name.toLowerCase().contains(query) ||
                a.email.toLowerCase().contains(query) ||
                (a.nfcUid != null && a.nfcUid!.toLowerCase().contains(query));
            if (!matchesQuery) return false;
          }
          if (_statusFilter != 'ALL' && a.status != _statusFilter) {
            return false;
          }
          if (_tierFilter != 'ALL' && a.tier.toLowerCase() != _tierFilter.toLowerCase()) {
            return false;
          }
          return true;
        }).toList();

        return Column(
          children: [
            // Controls header: Search & filter bar
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            hintText: 'Search attendees by name, email, or UID…',
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.purple.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.purple.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '${filtered.length} of ${allAttendees.length} Attendees',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.purpleAccent),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.cleaning_services, size: 20),
                        tooltip: 'Remove Duplicate Attendees',
                        onPressed: () async {
                          final count = await FirestoreService.instance.removeDuplicateAttendees(widget.eventId);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  count > 0
                                      ? 'Removed $count duplicate attendee documents.'
                                      : 'No duplicate attendees found.',
                                ),
                                backgroundColor: count > 0 ? Colors.green[800] : Colors.blueGrey[800],
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        const Text('Status: ', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        for (final s in ['ALL', AppConstants.statusInside, AppConstants.statusOutside, AppConstants.statusClaimed, AppConstants.statusRegistered])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: Text(s, style: const TextStyle(fontSize: 11)),
                              selected: _statusFilter == s,
                              onSelected: (sel) => setState(() => _statusFilter = sel ? s : 'ALL'),
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        const SizedBox(width: 12),
                        const Text('Tier: ', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        for (final t in tiers)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: Text(t, style: const TextStyle(fontSize: 11)),
                              selected: _tierFilter == t,
                              onSelected: (sel) => setState(() => _tierFilter = sel ? t : 'ALL'),
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Roster Table
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.search_off, size: 48, color: Colors.grey[600]),
                          const SizedBox(height: 12),
                          Text('No matching attendees', style: TextStyle(color: Colors.grey[400], fontSize: 16)),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: SizedBox(
                        width: double.infinity,
                        child: DataTable(
                          columnSpacing: 24,
                          horizontalMargin: 20,
                          headingRowHeight: 48,
                          dataRowMinHeight: 56,
                          dataRowMaxHeight: 64,
                          columns: const [
                            DataColumn(label: Text('ATTENDEE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('TIER', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('WRISTBAND UID', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('STATUS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('LAST SCAN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('OVERRIDE ACTION', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                          ],
                          rows: filtered.map((a) {
                            final isInside = a.status == AppConstants.statusInside;
                            final isProcessing = _processingAttendeeId == a.id;
                            final lastGate = a.lastScanGate ?? '—';
                            final lastTime = a.lastScanTime != null
                                ? DateFormat('HH:mm  dd MMM').format(a.lastScanTime!)
                                : '—';

                            return DataRow(
                              cells: [
                                // Name & Email
                                DataCell(
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                                      Text(a.email, style: TextStyle(color: Colors.grey[400], fontSize: 12)),
                                    ],
                                  ),
                                ),
                                // Tier
                                DataCell(_TierBadge(tier: a.tier)),
                                // UID
                                DataCell(
                                  Text(
                                    a.nfcUid != null ? UidFormatter.display(a.nfcUid!) : '— Unpaired —',
                                    style: TextStyle(
                                      fontFamily: a.nfcUid != null ? 'monospace' : null,
                                      fontSize: 12,
                                      color: a.nfcUid != null ? Colors.tealAccent : Colors.grey[500],
                                    ),
                                  ),
                                ),
                                // Status
                                DataCell(_StatusBadge(status: a.status)),
                                // Last scan
                                DataCell(
                                  Text(
                                    '$lastGate ($lastTime)',
                                    style: TextStyle(color: Colors.grey[400], fontSize: 12),
                                  ),
                                ),
                                // Override Action
                                DataCell(
                                  isProcessing
                                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (isInside)
                                              OutlinedButton.icon(
                                                icon: const Icon(Icons.logout, size: 14),
                                                label: const Text('Check Out'),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: Colors.orangeAccent,
                                                  side: const BorderSide(color: Colors.orangeAccent),
                                                  visualDensity: VisualDensity.compact,
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                ),
                                                onPressed: () => _overrideStatus(a, AppConstants.statusOutside),
                                              )
                                            else
                                              ElevatedButton.icon(
                                                icon: const Icon(Icons.login, size: 14),
                                                label: const Text('Check In'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: Colors.green[700],
                                                  foregroundColor: Colors.white,
                                                  visualDensity: VisualDensity.compact,
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                ),
                                                onPressed: () => _overrideStatus(a, AppConstants.statusInside),
                                              ),
                                            const SizedBox(width: 4),
                                            PopupMenuButton<String>(
                                              icon: const Icon(Icons.more_vert, size: 18),
                                              tooltip: 'More actions',
                                              onSelected: (val) {
                                                if (val == 'delete') {
                                                  _confirmDeleteAttendee(a);
                                                } else {
                                                  _overrideStatus(a, val);
                                                }
                                              },
                                              itemBuilder: (ctx) => [
                                                const PopupMenuItem(value: AppConstants.statusInside, child: Text('Force: INSIDE')),
                                                const PopupMenuItem(value: AppConstants.statusOutside, child: Text('Force: OUTSIDE')),
                                                const PopupMenuItem(value: AppConstants.statusClaimed, child: Text('Force: CLAIMED')),
                                                const PopupMenuItem(value: AppConstants.statusRegistered, child: Text('Force: REGISTERED')),
                                                const PopupMenuDivider(),
                                                const PopupMenuItem(
                                                  value: 'delete',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                                                      SizedBox(width: 8),
                                                      Text('Delete Attendee', style: TextStyle(color: Colors.redAccent)),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge({required this.status});

  Color _color() => switch (status) {
        AppConstants.statusInside => Colors.greenAccent,
        AppConstants.statusOutside => Colors.orangeAccent,
        AppConstants.statusClaimed => Colors.purpleAccent,
        _ => Colors.grey,
      };

  @override
  Widget build(BuildContext context) {
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            status,
            style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _TierBadge extends StatelessWidget {
  final String tier;
  const _TierBadge({required this.tier});

  Color _color() => switch (tier.toLowerCase()) {
        'vip' => Colors.amber,
        'staff' => Colors.blueAccent,
        'speaker' => Colors.tealAccent,
        _ => Colors.grey,
      };

  @override
  Widget build(BuildContext context) {
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        tier,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}
