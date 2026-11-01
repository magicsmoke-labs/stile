import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:stile/core/constants/app_constants.dart';
import 'package:stile/models/scan_log_model.dart';
import 'package:stile/providers/dashboard_provider.dart';

class DashboardScreen extends ConsumerWidget {
  final String eventId;
  final bool showAppBar;
  const DashboardScreen({
    super.key,
    required this.eventId,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final countsAsync = ref.watch(dashboardCountsProvider(eventId));
    final logsAsync = ref.watch(recentScanLogsProvider(eventId));

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Stats cards ──────────────────────────────────────────────────
        countsAsync.when(
          loading: () => const SizedBox(
            height: 140,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => _DashboardErrorCard(
            title: 'Stats Stream Unavailable',
            message: '$e',
            onRetry: () => ref.refresh(dashboardCountsProvider(eventId)),
          ),
          data: (counts) => _buildStatsSection(context, counts),
        ),

        const Divider(height: 1),

        // ── Scan log header ──────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              const Icon(Icons.receipt_long, size: 18),
              const SizedBox(width: 8),
              const Text(
                'Real-Time Scan Audit Log',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const Spacer(),
              Text(
                'Latest 50',
                style: TextStyle(color: Colors.grey[500], fontSize: 12),
              ),
            ],
          ),
        ),

        // ── Scan log list ────────────────────────────────────────────────
        Expanded(
          child: logsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: _DashboardErrorCard(
                title: 'Audit Log Unavailable',
                message: '$e',
                onRetry: () => ref.refresh(recentScanLogsProvider(eventId)),
              ),
            ),
            data: (logs) => logs.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.pending_outlined,
                              size: 48, color: Colors.grey[600]),
                          const SizedBox(height: 12),
                          Text(
                            'No scans yet',
                            style: TextStyle(
                                color: Colors.grey[500], fontSize: 16),
                          ),
                          Text(
                            'Scans will appear here in real-time',
                            style: TextStyle(
                                color: Colors.grey[600], fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: logs.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 64),
                    itemBuilder: (ctx, i) => _ScanLogTile(log: logs[i]),
                  ),
          ),
        ),
      ],
    );

    if (!showAppBar) return content;

    return Scaffold(
      backgroundColor: const Color(0xFF121316),
      appBar: AppBar(
        title: const Text('Live Dashboard'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: const BoxDecoration(
                      color: Colors.greenAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  const Text(
                    'LIVE',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.greenAccent,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: content,
    );
  }

  Widget _buildStatsSection(BuildContext context, Map<String, int> counts) {
    final total = counts['total'] ?? 0;
    final inside = counts['inside'] ?? 0;
    final outside = counts['outside'] ?? 0;
    final claimed = counts['claimed'] ?? 0;
    final paired = claimed + inside + outside; // total with a wristband

    // Occupancy percentage
    final occupancyPct = total > 0 ? (inside / total * 100) : 0.0;
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: GridView.count(
            crossAxisCount: isLandscape ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: isLandscape ? 2.8 : 2.4,
            children: [
              _StatCard(
                label: 'Registered',
                value: total,
                icon: Icons.people_outline,
                color: Colors.blueGrey,
              ),
              _StatCard(
                label: 'Wristbands Paired',
                value: paired,
                icon: Icons.nfc,
                color: Colors.purple,
              ),
              _StatCard(
                label: 'Currently Inside',
                value: inside,
                icon: Icons.meeting_room,
                color: Colors.green,
              ),
              _StatCard(
                label: 'Exited / Outside',
                value: outside,
                icon: Icons.exit_to_app,
                color: Colors.orange,
              ),
            ],
          ),
        ),
        // Occupancy bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Current Occupancy',
                    style: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 12,
                        fontWeight: FontWeight.w500),
                  ),
                  Text(
                    '$inside / $total  (${occupancyPct.toStringAsFixed(1)}%)',
                    style: TextStyle(color: Colors.grey[300], fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: total > 0 ? inside / total : 0,
                  minHeight: 8,
                  backgroundColor: Colors.grey[800],
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Colors.greenAccent),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color.withValues(alpha: 0.8), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$value',
                  style: TextStyle(
                    color: color,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    height: 1.0,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(color: Colors.grey[400], fontSize: 10),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanLogTile extends StatelessWidget {
  final ScanLogModel log;
  const _ScanLogTile({required this.log});

  @override
  Widget build(BuildContext context) {
    final isPass = log.result == AppConstants.resultPass;
    final isDenied = log.result == AppConstants.resultDeniedPassback;
    final isUnknown = log.result == AppConstants.resultUnknownTag;
    final isEntry = log.action == AppConstants.actionEntry;

    final Color iconColor;
    final IconData iconData;
    final Color tileAccent;

    if (isPass) {
      iconColor = isEntry ? Colors.green : Colors.blue;
      iconData = isEntry ? Icons.login_rounded : Icons.logout_rounded;
      tileAccent = isEntry ? Colors.green : Colors.blue;
    } else if (isDenied) {
      iconColor = Colors.red;
      iconData = Icons.block_rounded;
      tileAccent = Colors.red;
    } else {
      iconColor = Colors.orange;
      iconData = Icons.help_outline_rounded;
      tileAccent = Colors.orange;
    }

    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: tileAccent.withValues(alpha: 0.12),
        child: Icon(iconData, color: iconColor, size: 20),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              log.attendeeName ??
                  (isUnknown ? 'Unknown Tag' : log.attendeeId),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (isDenied)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border:
                    Border.all(color: Colors.red.withValues(alpha: 0.4)),
              ),
              child: const Text(
                'PASSBACK',
                style: TextStyle(
                    color: Colors.red,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5),
              ),
            ),
        ],
      ),
      subtitle: Row(
        children: [
          Text(
            log.gateId,
            style: TextStyle(fontSize: 11, color: Colors.grey[400]),
          ),
          Text(' · ', style: TextStyle(color: Colors.grey[600])),
          Text(
            log.action,
            style: TextStyle(
              fontSize: 11,
              color: isEntry ? Colors.green[400] : Colors.blue[400],
              fontWeight: FontWeight.w500,
            ),
          ),
          if (log.attendeeTier != null) ...[
            Text(' · ', style: TextStyle(color: Colors.grey[600])),
            Text(
              log.attendeeTier!,
              style: TextStyle(fontSize: 11, color: Colors.grey[500]),
            ),
          ],
        ],
      ),
      trailing: Text(
        DateFormat('HH:mm:ss').format(log.timestamp),
        style: const TextStyle(
          fontSize: 12,
          fontFamily: 'monospace',
          color: Colors.white60,
        ),
      ),
    );
  }
}

class _DashboardErrorCard extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback? onRetry;

  const _DashboardErrorCard({
    required this.title,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sync_problem, color: Colors.redAccent, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.redAccent),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh, size: 14),
              label: const Text('Retry', style: TextStyle(fontSize: 11)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
                side: const BorderSide(color: Colors.redAccent),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}
