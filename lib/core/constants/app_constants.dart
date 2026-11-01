class AppConstants {
  AppConstants._();

  // Firestore collection paths
  static const String eventsCollection = 'events';
  static const String attendeesCollection = 'attendees';
  static const String uidsCollection = 'uids';
  static const String scanLogsCollection = 'scan_logs';

  // Attendee statuses
  static const String statusRegistered = 'REGISTERED';
  static const String statusClaimed = 'CLAIMED';
  static const String statusInside = 'INSIDE';
  static const String statusOutside = 'OUTSIDE';

  // Scan actions
  static const String actionEntry = 'ENTRY';
  static const String actionExit = 'EXIT';

  // Scan results
  static const String resultPass = 'PASS';
  static const String resultDeniedPassback = 'DENIED_PASSBACK';
  static const String resultUnknownTag = 'UNKNOWN_TAG';

  // Tiers
  static const List<String> defaultTiers = ['General', 'VIP', 'Staff', 'Speaker'];

  // NFC debounce
  static const Duration nfcDebounce = Duration(milliseconds: 1500);

  // UI
  static const Duration feedbackDisplayDuration = Duration(seconds: 3);
}
