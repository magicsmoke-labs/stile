import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/models/scan_log_model.dart';
import 'package:stile/services/firestore_service.dart';

final dashboardCountsProvider = StreamProvider.family<Map<String, int>, String>(
  (ref, eventId) => FirestoreService.instance.watchDashboardCounts(eventId),
);

final recentScanLogsProvider = StreamProvider.family<List<ScanLogModel>, String>(
  (ref, eventId) => FirestoreService.instance.watchRecentScanLogs(eventId),
);
