import 'package:flutter/services.dart';

/// Native haptic feedback service wrapping Flutter's HapticFeedback.
class HapticService {
  HapticService._();
  static final HapticService instance = HapticService._();

  /// Medium impact on successful scan, check-in, or entry approval.
  Future<void> success() async {
    await HapticFeedback.mediumImpact();
  }

  /// Heavy impact on denied, passback, or errors.
  Future<void> error() async {
    await HapticFeedback.heavyImpact();
  }

  /// Heavy impact on warnings.
  Future<void> warning() async {
    await HapticFeedback.heavyImpact();
  }

  /// Medium impact on wristband pairing.
  Future<void> pairing() async {
    await HapticFeedback.mediumImpact();
  }

  /// Selection click for minor interactions or unrecognized tags.
  Future<void> tick() async {
    await HapticFeedback.selectionClick();
  }

  /// Generic buzz vibration.
  Future<void> vibrate() async {
    await HapticFeedback.vibrate();
  }
}
