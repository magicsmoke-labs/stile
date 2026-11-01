import 'dart:async';
import 'dart:io';

import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';
import 'package:stile/core/utils/uid_formatter.dart';

enum NfcAvailability { available, disabled, notSupported }

class NfcService {
  NfcService._();
  static final NfcService instance = NfcService._();

  bool _sessionActive = false;

  /// Returns current NFC hardware availability.
  Future<NfcAvailability> checkAvailability() async {
    try {
      final avail = await FlutterNfcKit.nfcAvailability;
      switch (avail) {
        case NFCAvailability.available:
          return NfcAvailability.available;
        case NFCAvailability.disabled:
          return NfcAvailability.disabled;
        case NFCAvailability.not_supported:
          return NfcAvailability.notSupported;
      }
    } catch (_) {
      return NfcAvailability.notSupported;
    }
  }

  /// Polls once for an NFC tag and returns its normalized UID.
  /// [iosAlertMessage] is shown to the user in the iOS system NFC sheet.
  Future<String?> pollOnce({
    String iosAlertMessage = 'Hold your wristband near the top of the phone',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_sessionActive) return null;
    _sessionActive = true;
    try {
      final tag = await FlutterNfcKit.poll(
        timeout: timeout,
        iosMultipleTagMessage: 'Multiple tags detected — use one wristband at a time',
        iosAlertMessage: iosAlertMessage,
        androidPlatformSound: false,
        androidCheckNDEF: false,
        readIso14443A: true,
        readIso14443B: true,
      );
      return UidFormatter.normalize(tag.id);
    } catch (e) {
      // iOS cancels or timeout: not a crash
      return null;
    } finally {
      await _finishSession();
    }
  }

  /// Starts a continuous polling loop, calling [onUid] for each detected tag.
  /// [debounce] prevents firing for the same UID within the debounce window.
  /// Returns a [StreamSubscription] — cancel the subscription to stop.
  StreamSubscription<String> startContinuousPolling({
    required void Function(String uid) onUid,
    void Function(Object error)? onError,
    Duration debounce = const Duration(milliseconds: 1500),
    String iosAlertMessage = 'Hold wristband near phone',
  }) {
    final controller = StreamController<String>();

    // Drive the controller from a loop
    _continuousLoop(
      controller: controller,
      debounce: debounce,
      iosAlertMessage: iosAlertMessage,
    );

    return controller.stream.listen(
      onUid,
      onError: onError,
      cancelOnError: false,
    );
  }

  String? _lastUid;
  DateTime? _lastScanTime;

  Future<void> _continuousLoop({
    required StreamController<String> controller,
    required Duration debounce,
    required String iosAlertMessage,
  }) async {
    while (!controller.isClosed) {
      try {
        _sessionActive = true;
        final tag = await FlutterNfcKit.poll(
          timeout: const Duration(seconds: 30),
          iosMultipleTagMessage: 'Use one wristband at a time',
          iosAlertMessage: iosAlertMessage,
          androidPlatformSound: false,
          androidCheckNDEF: false,
          readIso14443A: true,
          readIso14443B: true,
        );
        final uid = UidFormatter.normalize(tag.id);

        final now = DateTime.now();
        final isDuplicate = uid == _lastUid &&
            _lastScanTime != null &&
            now.difference(_lastScanTime!) < debounce;

        if (!isDuplicate && !controller.isClosed) {
          _lastUid = uid;
          _lastScanTime = now;
          controller.add(uid);
        }
      } catch (e) {
        if (!controller.isClosed) {
          // On iOS, a cancelled/timed-out session is normal — just restart
          if (Platform.isIOS) {
            await Future.delayed(const Duration(milliseconds: 200));
          }
        }
      } finally {
        await _finishSession();
      }
    }
  }

  Future<void> _finishSession({String? iosAlertMessage, String? iosErrorMessage}) async {
    try {
      await FlutterNfcKit.finish(
        iosAlertMessage: iosAlertMessage,
        iosErrorMessage: iosErrorMessage,
      );
    } catch (_) {
      // Silently ignore finish errors
    }
    _sessionActive = false;
  }

  /// Explicitly close any open NFC session (call on screen dispose).
  Future<void> stopSession({String? iosErrorMessage}) async {
    if (_sessionActive) {
      await _finishSession(iosErrorMessage: iosErrorMessage ?? 'Session ended');
    }
  }
}
