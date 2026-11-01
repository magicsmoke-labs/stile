import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:stile/models/event_model.dart';
import 'package:stile/providers/auth_provider.dart';
import 'package:stile/providers/dashboard_provider.dart';
import 'package:stile/providers/event_provider.dart';
import 'package:stile/screens/admin/team_access_view.dart';
import 'package:stile/screens/attendees/attendee_roster_view.dart';
import 'package:stile/screens/csv_import/csv_import_screen.dart';
import 'package:stile/screens/dashboard/dashboard_screen.dart';
import 'package:stile/screens/gate/entry_gate_screen.dart';
import 'package:stile/screens/gate/exit_gate_screen.dart';
import 'package:stile/screens/pairing/pairing_screen.dart';
import 'package:stile/services/auth_service.dart';
import 'package:stile/services/firestore_service.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _desktopNavIndex = 0;
  bool _sidebarExtended = true;
  static final Set<String> _cleanedEventIds = {};

  void _triggerOneTimeCleanup(String eventId) {
    if (_cleanedEventIds.add(eventId)) {
      FirestoreService.instance.removeDuplicateAttendees(eventId).catchError((e) {
        debugPrint('[FirestoreService] Auto-deduplication error: $e');
        return 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final eventsAsync = ref.watch(eventsStreamProvider);
    final selectedEventId = ref.watch(selectedEventIdProvider);
    final isDesktop = kIsWeb || MediaQuery.sizeOf(context).width >= 900;

    return eventsAsync.when(
      loading: () => const Scaffold(
        backgroundColor: Color(0xFF121316),
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: const Color(0xFF121316),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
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
                      const Icon(Icons.sync_problem, color: Colors.redAccent, size: 48),
                      const SizedBox(height: 16),
                      const Text(
                        'Unable to Sync Events',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$e',
                        style: TextStyle(color: Colors.grey[400], fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ElevatedButton.icon(
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Retry'),
                            onPressed: () => ref.refresh(eventsStreamProvider),
                          ),
                          const SizedBox(width: 12),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.logout, size: 16),
                            label: const Text('Sign Out'),
                            onPressed: () => AuthService.instance.signOut(),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      data: (events) {
        if (events.isEmpty) {
          return Scaffold(
            backgroundColor: const Color(0xFF121316),
            appBar: AppBar(
              title: const Text('Stile'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Create Event',
                  onPressed: _showCreateEventDialog,
                ),
                IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: 'Sign Out',
                  onPressed: () => AuthService.instance.signOut(),
                ),
              ],
            ),
            body: _buildEmptyState(context),
          );
        }

        // Auto-select first event if none selected
        final effectiveEventId = selectedEventId ?? events.first.id;
        _triggerOneTimeCleanup(effectiveEventId);
        if (selectedEventId == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && ref.read(selectedEventIdProvider) == null) {
              ref.read(selectedEventIdProvider.notifier).state = events.first.id;
            }
          });
        }

        if (isDesktop) {
          return _buildDesktopShell(context, events, effectiveEventId);
        }

        // Mobile handheld staff view
        return _buildMobileShell(context, events, effectiveEventId);
      },
    );
  }

  // ── Desktop / Web Admin Dashboard Shell ───────────────────────────────────

  Widget _buildDesktopShell(
    BuildContext context,
    List<EventModel> events,
    String eventId,
  ) {
    final activeEvent = events.firstWhere(
      (e) => e.id == eventId,
      orElse: () => events.first,
    );
    final currentUser = ref.watch(currentUserProfileProvider).valueOrNull;
    final isAdmin = currentUser?.isAdmin == true;

    if (_desktopNavIndex == 4 && !isAdmin) {
      _desktopNavIndex = 0;
    }

    return Scaffold(
      backgroundColor: const Color(0xFF121316),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              IconButton(
                icon: Icon(_sidebarExtended ? Icons.menu_open : Icons.menu),
                tooltip: _sidebarExtended ? 'Collapse Sidebar' : 'Expand Sidebar',
                onPressed: () => setState(() => _sidebarExtended = !_sidebarExtended),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.nfc, color: Colors.purpleAccent, size: 28),
              const SizedBox(width: 10),
              const Text(
                'STILE ADMIN',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, letterSpacing: 1.5),
              ),
              const SizedBox(width: 24),

              // Active Event Selector Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white12),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: eventId,
                    icon: const Icon(Icons.arrow_drop_down, color: Colors.white70),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                    dropdownColor: const Color(0xFF1E1E2E),
                    items: events
                        .map((e) => DropdownMenuItem(
                              value: e.id,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.event, size: 16, color: Colors.purpleAccent),
                                  const SizedBox(width: 8),
                                  Text(e.name),
                                ],
                              ),
                            ))
                        .toList(),
                    onChanged: (id) {
                      if (id != null) {
                        ref.read(selectedEventIdProvider.notifier).state = id;
                      }
                    },
                  ),
                ),
              ),

              const Spacer(),

              // Live Occupancy Badge
              Consumer(
                builder: (ctx, ref, _) {
                  final countsAsync = ref.watch(dashboardCountsProvider(eventId));
                  return countsAsync.when(
                    data: (counts) {
                      final total = counts['total'] ?? 0;
                      final inside = counts['inside'] ?? 0;
                      final pct = total > 0 ? (inside / total * 100) : 0.0;
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.blue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.blueAccent.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.people, size: 15, color: Colors.lightBlueAccent),
                            const SizedBox(width: 6),
                            Text(
                              'Occupancy: ${pct.toStringAsFixed(1)}% ($inside/$total)',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.lightBlueAccent),
                            ),
                          ],
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                  );
                },
              ),

              const SizedBox(width: 14),

              // Live Sync status badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: Colors.greenAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'LIVE SYNC',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.greenAccent,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              IconButton(
                icon: const Icon(Icons.add_circle_outline, color: Colors.purpleAccent),
                tooltip: 'Create Event',
                onPressed: _showCreateEventDialog,
              ),

              const SizedBox(width: 8),

              // User Info & Sign Out
              if (currentUser != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: Colors.purple.withValues(alpha: 0.3),
                        backgroundImage: currentUser.photoUrl.isNotEmpty
                            ? NetworkImage(currentUser.photoUrl)
                            : null,
                        child: currentUser.photoUrl.isEmpty
                            ? Text(
                                currentUser.displayName.isNotEmpty
                                    ? currentUser.displayName[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                              )
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        currentUser.displayName.isNotEmpty
                            ? currentUser.displayName
                            : currentUser.email,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: isAdmin ? Colors.purpleAccent : Colors.greenAccent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          currentUser.role.toUpperCase(),
                          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.black),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
              ],

              IconButton(
                icon: const Icon(Icons.logout, size: 20, color: Colors.white70),
                tooltip: 'Sign Out',
                onPressed: () => AuthService.instance.signOut(),
              ),
            ],
          ),
        ),
      ),
      body: Row(
        children: [
          // Collapsible Navigation Rail
          NavigationRail(
            extended: _sidebarExtended,
            selectedIndex: _desktopNavIndex,
            minExtendedWidth: 200,
            onDestinationSelected: (idx) => setState(() => _desktopNavIndex = idx),
            backgroundColor: Theme.of(context).colorScheme.surface,
            destinations: [
              const NavigationRailDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard, color: Colors.purpleAccent),
                label: Text('Dashboard'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.people_outline),
                selectedIcon: Icon(Icons.people, color: Colors.purpleAccent),
                label: Text('Attendees'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.upload_file_outlined),
                selectedIcon: Icon(Icons.upload_file, color: Colors.purpleAccent),
                label: Text('CSV Import'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.event_note_outlined),
                selectedIcon: Icon(Icons.event_note, color: Colors.purpleAccent),
                label: Text('Manage Events'),
              ),
              if (isAdmin)
                const NavigationRailDestination(
                  icon: Icon(Icons.admin_panel_settings_outlined),
                  selectedIcon: Icon(Icons.admin_panel_settings, color: Colors.purpleAccent),
                  label: Text('Team Access'),
                ),
            ],
          ),
          const VerticalDivider(width: 1, thickness: 1, color: Colors.white10),

          // Primary View Panel
          Expanded(
            child: _buildDesktopPrimaryView(context, events, eventId, activeEvent, isAdmin),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopPrimaryView(
    BuildContext context,
    List<EventModel> events,
    String eventId,
    EventModel activeEvent,
    bool isAdmin,
  ) {
    return switch (_desktopNavIndex) {
      0 => DashboardScreen(eventId: eventId, showAppBar: false),
      1 => AttendeeRosterView(eventId: eventId),
      2 => CsvImportScreen(eventId: eventId, showAppBar: false),
      3 => _buildEventManagementView(context, events, eventId),
      4 when isAdmin => const TeamAccessView(),
      _ => DashboardScreen(eventId: eventId, showAppBar: false),
    };
  }

  Widget _buildEventManagementView(
    BuildContext context,
    List<EventModel> events,
    String activeEventId,
  ) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Event Management',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Select an active event or create a new one.',
                    style: TextStyle(color: Colors.grey[400], fontSize: 13),
                  ),
                ],
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('New Event'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.purple,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                onPressed: _showCreateEventDialog,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: ListView.separated(
              itemCount: events.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (ctx, i) {
                final e = events[i];
                final isActive = e.id == activeEventId;
                final createdDate = DateFormat('dd MMM yyyy, HH:mm').format(e.createdAt);

                return Card(
                  color: isActive
                      ? Colors.purple.withValues(alpha: 0.12)
                      : Theme.of(context).colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isActive ? Colors.purpleAccent : Colors.white12,
                      width: isActive ? 2 : 1,
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor: isActive
                          ? Colors.purpleAccent.withValues(alpha: 0.2)
                          : Colors.grey.withValues(alpha: 0.1),
                      child: Icon(
                        Icons.event,
                        color: isActive ? Colors.purpleAccent : Colors.grey,
                      ),
                    ),
                    title: Row(
                      children: [
                        Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        if (isActive) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.purple,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text('ACTIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      'Created: $createdDate${e.description != null && e.description!.isNotEmpty ? '  —  ${e.description}' : ''}',
                      style: TextStyle(color: Colors.grey[400], fontSize: 12),
                    ),
                    trailing: isActive
                        ? const Icon(Icons.check_circle, color: Colors.purpleAccent)
                        : OutlinedButton(
                            child: const Text('Switch to Event'),
                            onPressed: () {
                              ref.read(selectedEventIdProvider.notifier).state = e.id;
                              setState(() => _desktopNavIndex = 0);
                            },
                          ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── Mobile Handheld Shell ─────────────────────────────────────────────────

  Widget _buildMobileShell(
    BuildContext context,
    List<EventModel> events,
    String? selectedEventId,
  ) {
    return Scaffold(
      backgroundColor: const Color(0xFF121316),
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.nfc, size: 28),
            SizedBox(width: 8),
            Text('Stile', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Create Event',
            onPressed: _showCreateEventDialog,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: () => AuthService.instance.signOut(),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildEventSelector(context, events, selectedEventId),
          if (selectedEventId != null) ...[
            const SizedBox(height: 8),
            Expanded(child: _buildModeGrid(context, selectedEventId)),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.event_seat_outlined, size: 80, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text(
              'No events yet',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.grey[600]),
            ),
            const SizedBox(height: 8),
            Text(
              'Create your first event to get started',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.grey[500]),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Create Event'),
              onPressed: _showCreateEventDialog,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventSelector(
    BuildContext context,
    List<EventModel> events,
    String? selectedId,
  ) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Active Event', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.grey)),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            initialValue: selectedId,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.event),
              hintText: 'Select an event',
            ),
            items: events
                .map((e) => DropdownMenuItem(value: e.id, child: Text(e.name)))
                .toList(),
            onChanged: (value) {
              ref.read(selectedEventIdProvider.notifier).state = value;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildModeGrid(BuildContext context, String eventId) {
    return OrientationBuilder(
      builder: (context, orientation) {
        final isLandscape = orientation == Orientation.landscape;
        return Padding(
          padding: const EdgeInsets.all(16),
          child: GridView.count(
            crossAxisCount: isLandscape ? 4 : 2,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            childAspectRatio: isLandscape ? 1.3 : 1.1,
            children: [
              _ModeCard(
                icon: Icons.upload_file,
                label: 'Import CSV',
                subtitle: 'Batch register attendees',
                color: Colors.blue,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CsvImportScreen(eventId: eventId),
                  ),
                ),
              ),
              _ModeCard(
                icon: Icons.nfc,
                label: 'Pair Wristbands',
                subtitle: 'Link bands to attendees',
                color: Colors.purple,
                onTap: () {
                  if (kIsWeb) {
                    _showWebNfcUnavailableDialog(context);
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PairingScreen(eventId: eventId),
                    ),
                  );
                },
              ),
              _ModeCard(
                icon: Icons.login,
                label: 'Entry Gate',
                subtitle: 'Check attendees in',
                color: Colors.green,
                onTap: () {
                  if (kIsWeb) {
                    _showWebNfcUnavailableDialog(context);
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EntryGateScreen(eventId: eventId),
                    ),
                  );
                },
              ),
              _ModeCard(
                icon: Icons.logout,
                label: 'Exit Gate',
                subtitle: 'Check attendees out',
                color: Colors.orange,
                onTap: () {
                  if (kIsWeb) {
                    _showWebNfcUnavailableDialog(context);
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExitGateScreen(eventId: eventId),
                    ),
                  );
                },
              ),
              _ModeCard(
                icon: Icons.dashboard,
                label: 'Dashboard',
                subtitle: 'Live venue stats',
                color: Colors.teal,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DashboardScreen(eventId: eventId),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showWebNfcUnavailableDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.info_outline, color: Colors.blueAccent),
            SizedBox(width: 8),
            Text('NFC Hardware Required'),
          ],
        ),
        content: const Text(
          'Hardware wristband NFC scanning requires an Android or iOS device.\n\n'
          'On Web, you can manage the event, view real-time stats, and perform manual check-in overrides from the Attendees roster.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _showCreateEventDialog() async {
    final nameController = TextEditingController();
    final descController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create New Event'),
        content: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Event Name *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: descController,
                  decoration: const InputDecoration(labelText: 'Description (optional)'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (result == true && mounted) {
      try {
        final event = await FirestoreService.instance.createEvent(
          nameController.text.trim(),
          description: descController.text.trim().isEmpty ? null : descController.text.trim(),
        );
        ref.read(selectedEventIdProvider.notifier).state = event.id;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to create event: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ModeCard({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 32),
              ),
              const SizedBox(height: 10),
              Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
