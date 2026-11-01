import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:stile/models/app_user_model.dart';
import 'package:stile/providers/auth_provider.dart';
import 'package:stile/services/auth_service.dart';

class TeamAccessView extends ConsumerStatefulWidget {
  const TeamAccessView({super.key});

  @override
  ConsumerState<TeamAccessView> createState() => _TeamAccessViewState();
}

class _TeamAccessViewState extends ConsumerState<TeamAccessView> {
  final _searchController = TextEditingController();
  String _roleFilter = 'ALL';
  String? _updatingUserId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _updateRole(AppUserModel user, String newRole) async {
    final currentProfile = ref.read(currentUserProfileProvider).valueOrNull;
    if (currentProfile?.uid == user.uid && newRole != 'admin') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Demote Yourself?'),
          content: const Text(
            'You are changing your own role from Admin. You will lose access to Team Access and Admin features.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Proceed'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    setState(() => _updatingUserId = user.uid);
    try {
      await AuthService.instance.updateUserRole(user.uid, newRole);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${user.displayName.isNotEmpty ? user.displayName : user.email} updated to $newRole'),
            backgroundColor: Colors.purple[800],
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update role: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingUserId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allUsersAsync = ref.watch(allUsersProvider);
    final currentUser = ref.watch(currentUserProfileProvider).valueOrNull;

    return allUsersAsync.when(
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
                    const Text('Unable to Load Team Access', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text('$e', style: TextStyle(color: Colors.grey[400], fontSize: 12), textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry'),
                      onPressed: () => ref.refresh(allUsersProvider),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      data: (users) {
        final query = _searchController.text.trim().toLowerCase();
        final filtered = users.where((u) {
          if (query.isNotEmpty) {
            final matches = u.displayName.toLowerCase().contains(query) ||
                u.email.toLowerCase().contains(query);
            if (!matches) return false;
          }
          if (_roleFilter != 'ALL' && u.role != _roleFilter) {
            return false;
          }
          return true;
        }).toList();

        final adminCount = users.where((u) => u.role == 'admin').length;
        final scannerCount = users.where((u) => u.role == 'scanner').length;
        final pendingCount = users.where((u) => u.role == 'pending').length;

        return Column(
          children: [
            // Top Controls & Stats
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.admin_panel_settings, color: Colors.purpleAccent, size: 26),
                      const SizedBox(width: 10),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Team Access & Role-Based Control',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Approve staff and assign Scanner or Administrator permissions.',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                      const Spacer(),
                      // Stats chips
                      _CountChip(label: 'Total', count: users.length, color: Colors.grey),
                      const SizedBox(width: 8),
                      _CountChip(label: 'Admins', count: adminCount, color: Colors.purpleAccent),
                      const SizedBox(width: 8),
                      _CountChip(label: 'Scanners', count: scannerCount, color: Colors.greenAccent),
                      const SizedBox(width: 8),
                      _CountChip(label: 'Pending', count: pendingCount, color: Colors.amber),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            hintText: 'Search team by name or email…',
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
                      Wrap(
                        spacing: 8,
                        children: ['ALL', 'admin', 'scanner', 'pending'].map((r) {
                          return FilterChip(
                            label: Text(r.toUpperCase(), style: const TextStyle(fontSize: 11)),
                            selected: _roleFilter == r,
                            onSelected: (sel) => setState(() => _roleFilter = sel ? r : 'ALL'),
                            visualDensity: VisualDensity.compact,
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // User Table
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.people_outline, size: 48, color: Colors.grey[600]),
                          const SizedBox(height: 12),
                          Text('No staff members found', style: TextStyle(color: Colors.grey[400], fontSize: 16)),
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
                            DataColumn(label: Text('MEMBER', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('EMAIL', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('JOINED', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('ROLE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                            DataColumn(label: Text('ASSIGN ROLE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, letterSpacing: 1))),
                          ],
                          rows: filtered.map((u) {
                            final isMe = currentUser?.uid == u.uid;
                            final isUpdating = _updatingUserId == u.uid;
                            final joined = u.createdAt != null
                                ? DateFormat('dd MMM yyyy').format(u.createdAt!)
                                : '—';

                            return DataRow(
                              cells: [
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: Colors.purple.withValues(alpha: 0.2),
                                        backgroundImage: u.photoUrl.isNotEmpty ? NetworkImage(u.photoUrl) : null,
                                        child: u.photoUrl.isEmpty
                                            ? Text(
                                                u.displayName.isNotEmpty ? u.displayName[0].toUpperCase() : '?',
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        u.displayName.isNotEmpty ? u.displayName : 'Unnamed User',
                                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                      ),
                                      if (isMe) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.purpleAccent.withValues(alpha: 0.2),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Text('You', style: TextStyle(fontSize: 10, color: Colors.purpleAccent, fontWeight: FontWeight.bold)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                DataCell(Text(u.email, style: TextStyle(color: Colors.grey[400], fontSize: 13))),
                                DataCell(Text(joined, style: TextStyle(color: Colors.grey[500], fontSize: 12))),
                                DataCell(_RoleBadge(role: u.role)),
                                DataCell(
                                  isUpdating
                                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                      : DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            value: u.role,
                                            dropdownColor: const Color(0xFF1E1E2E),
                                            style: const TextStyle(fontSize: 13, color: Colors.white),
                                            items: const [
                                              DropdownMenuItem(value: 'admin', child: Text('Admin')),
                                              DropdownMenuItem(value: 'scanner', child: Text('Scanner')),
                                              DropdownMenuItem(value: 'pending', child: Text('Pending')),
                                            ],
                                            onChanged: (newRole) {
                                              if (newRole != null && newRole != u.role) {
                                                _updateRole(u, newRole);
                                              }
                                            },
                                          ),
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

class _RoleBadge extends StatelessWidget {
  final String role;
  const _RoleBadge({required this.role});

  Color _color() => switch (role) {
        'admin' => Colors.purpleAccent,
        'scanner' => Colors.greenAccent,
        _ => Colors.amber,
      };

  @override
  Widget build(BuildContext context) {
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        role.toUpperCase(),
        style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 0.8),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _CountChip({required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label: ', style: TextStyle(color: Colors.grey[400], fontSize: 11)),
          Text('$count', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
        ],
      ),
    );
  }
}
