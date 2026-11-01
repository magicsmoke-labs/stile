import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:stile/core/constants/app_constants.dart';
import 'package:stile/models/attendee_model.dart';
import 'package:stile/models/event_model.dart';
import 'package:stile/models/scan_log_model.dart';
import 'package:stile/models/uid_mapping_model.dart';
import 'package:uuid/uuid.dart';

enum GateTransactionResult {
  pass,
  deniedPassback,
  unknownTag,
  alreadyOutside,
}

class GateScanOutcome {
  final GateTransactionResult result;
  final AttendeeModel? attendee;
  final String? lastScanGate;
  final DateTime? lastScanTime;

  const GateScanOutcome({
    required this.result,
    this.attendee,
    this.lastScanGate,
    this.lastScanTime,
  });
}

class _AttendeeLookup {
  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic> data;
  const _AttendeeLookup(this.reference, this.data);
}

class FirestoreService {
  FirestoreService._();
  static final FirestoreService instance = FirestoreService._();

  final _db = FirebaseFirestore.instance;
  final _uuid = const Uuid();

  // ── Collection helpers ──────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> _attendees(String eventId) =>
      _db.collection(AppConstants.eventsCollection).doc(eventId).collection(AppConstants.attendeesCollection);

  CollectionReference<Map<String, dynamic>> _uids(String eventId) =>
      _db.collection(AppConstants.eventsCollection).doc(eventId).collection(AppConstants.uidsCollection);

  CollectionReference<Map<String, dynamic>> _scanLogs(String eventId) =>
      _db.collection(AppConstants.eventsCollection).doc(eventId).collection(AppConstants.scanLogsCollection);

  CollectionReference<Map<String, dynamic>> get _events =>
      _db.collection(AppConstants.eventsCollection);

  // ── Events ──────────────────────────────────────────────────────────────────

  Stream<List<EventModel>> watchEvents() {
    return _events.orderBy('createdAt', descending: true).snapshots().map(
          (snap) => snap.docs.map((d) => EventModel.fromFirestore(d)).toList(),
        );
  }

  Future<EventModel> createEvent(String name, {String? description}) async {
    final ref = _events.doc();
    final event = EventModel(
      id: ref.id,
      name: name,
      description: description,
      createdAt: DateTime.now(),
    );
    await ref.set(event.toFirestore());
    return event;
  }

  // ── Attendees ───────────────────────────────────────────────────────────────

  Stream<List<AttendeeModel>> watchAttendees(String eventId) {
    return _attendees(eventId)
        .orderBy('name')
        .snapshots()
        .map((snap) => snap.docs.map((d) => AttendeeModel.fromFirestore(d)).toList());
  }

  Future<AttendeeModel?> getAttendee(String eventId, String attendeeId) async {
    final doc = await _attendees(eventId).doc(attendeeId).get();
    if (!doc.exists) return null;
    return AttendeeModel.fromFirestore(doc);
  }

  /// Deletes an attendee document and removes any active wristband link from UID mappings.
  Future<void> deleteAttendee(String eventId, String attendeeId) async {
    final attendeeRef = _attendees(eventId).doc(attendeeId);
    final attendeeSnap = await attendeeRef.get();

    final batch = _db.batch();
    batch.delete(attendeeRef);

    if (attendeeSnap.exists) {
      final data = attendeeSnap.data();
      final nfcUid = (data?['nfcUid'] ?? data?['wristbandId']) as String?;
      if (nfcUid != null && nfcUid.trim().isNotEmpty) {
        batch.delete(_uids(eventId).doc(nfcUid.trim()));
      }
    }

    // Also remove any reverse UID mappings pointing to this attendee
    try {
      final uidSnaps = await _uids(eventId).where('attendeeId', isEqualTo: attendeeId).get();
      for (final doc in uidSnaps.docs) {
        batch.delete(doc.reference);
      }
    } catch (_) {}

    await batch.commit();
  }

  /// Batch-writes attendees from CSV, matching existing attendees by email or name to prevent duplicates.
  /// Updates profile metadata non-destructively for existing attendees without resetting wristband
  /// or check-in state. Inserts new attendees with deterministic IDs and initial state.
  /// Chunks operations into batches of 400 and returns the count of new records created.
  Future<int> batchWriteAttendees(
    String eventId,
    List<Map<String, dynamic>> records,
  ) async {
    final attendeesRef = _attendees(eventId);

    // 1. Pre-fetch Existing Attendees & build lookup maps
    final snap = await attendeesRef.get();
    final existingByEmail = <String, _AttendeeLookup>{};
    final existingByName = <String, _AttendeeLookup>{};

    for (final doc in snap.docs) {
      final data = doc.data();
      final email = (data['email'] as String? ?? '').trim().toLowerCase();
      final name = (data['name'] as String? ?? '').trim().toLowerCase();
      final lookup = _AttendeeLookup(doc.reference, data);
      if (email.isNotEmpty) {
        existingByEmail[email] = lookup;
      }
      if (name.isNotEmpty) {
        existingByName[name] = lookup;
      }
    }

    // 2. Match and Prevent Duplicates
    WriteBatch batch = _db.batch();
    int batchOps = 0;
    final batchRefs = <DocumentReference<Map<String, dynamic>>>{};
    int createdCount = 0;

    for (final row in records) {
      final cleanName = (row['name'] ?? '').toString().trim().toLowerCase();
      final cleanEmail = (row['email'] ?? '').toString().trim().toLowerCase();
      if (cleanName.isEmpty && cleanEmail.isEmpty) continue;

      final existingDoc = (cleanEmail.isNotEmpty ? existingByEmail[cleanEmail] : null) ??
          (cleanName.isNotEmpty ? existingByName[cleanName] : null);

      final DocumentReference<Map<String, dynamic>> docRef;
      final bool isExisting = existingDoc != null;

      if (isExisting) {
        docRef = existingDoc.reference;
      } else {
        String docId;
        if (cleanEmail.isNotEmpty) {
          docId = cleanEmail.replaceAll(RegExp(r'[^a-z0-9_]'), '_');
        } else {
          docId = cleanName.replaceAll(RegExp(r'[^a-z0-9_]'), '_');
        }
        docId = docId.replaceAll(RegExp(r'^_+|_+$'), '');
        if (docId.isEmpty) {
          docId = 'attendee_${cleanName.hashCode.abs()}';
        }
        docRef = attendeesRef.doc(docId);
      }

      // Chunk batches by 400 operations and avoid duplicate writes to the same docRef in a single batch
      if (batchRefs.contains(docRef) || batchOps >= 400) {
        await batch.commit();
        batch = _db.batch();
        batchOps = 0;
        batchRefs.clear();
      }

      if (isExisting) {
        // CASE A: ATTENDEE ALREADY EXISTS
        // DO NOT create a new document.
        // Update ONLY non-destructive metadata fields using batch.update().
        // NEVER touch or reset wristbandId, nfcUid, isInside, or check-in timestamps.
        final updateData = <String, dynamic>{
          'updatedAt': FieldValue.serverTimestamp(),
        };
        final rowName = (row['name'] as String?)?.trim();
        if (rowName != null && rowName.isNotEmpty) {
          updateData['name'] = rowName;
        }
        final firstName = (row['firstName'] as String?)?.trim();
        if (firstName != null && firstName.isNotEmpty) {
          updateData['firstName'] = firstName;
        }
        final lastName = (row['lastName'] as String?)?.trim();
        if (lastName != null && lastName.isNotEmpty) {
          updateData['lastName'] = lastName;
        }
        if (cleanEmail.isNotEmpty) {
          updateData['email'] = cleanEmail;
        }
        final tier = (row['tier'] as String?)?.trim();
        if (tier != null && tier.isNotEmpty) {
          updateData['tier'] = tier;
        }
        final ticketId = ((row['ticketId'] ?? row['id']) as String?)?.trim();
        if (ticketId != null && ticketId.isNotEmpty) {
          updateData['ticketId'] = ticketId;
        }
        final notes = row['notes']?.toString().trim();
        if (notes != null && notes.isNotEmpty) {
          updateData['notes'] = notes;
        }
        final custom = row['customMetadata'];
        if (custom is Map<String, dynamic> && custom.isNotEmpty) {
          updateData['customMetadata'] = custom;
        }

        // Strictly ensure forbidden state fields are NOT in updateData
        updateData.remove('wristbandId');
        updateData.remove('nfcUid');
        updateData.remove('isInside');
        updateData.remove('status');
        updateData.remove('createdAt');
        updateData.remove('lastScanGate');
        updateData.remove('lastScanTime');
        updateData.remove('lastGate');
        updateData.remove('lastCheckIn');
        updateData.remove('checkInHistory');

        batch.update(docRef, updateData);
        batchRefs.add(docRef);
        batchOps++;

        // Update local lookup data
        if (cleanEmail.isNotEmpty) existingByEmail[cleanEmail] = existingDoc;
        if (cleanName.isNotEmpty) existingByName[cleanName] = existingDoc;
      } else {
        // CASE B: NEW ATTENDEE
        final newRecord = <String, dynamic>{
          ...row,
          'status': AppConstants.statusRegistered,
          'wristbandId': null,
          'nfcUid': null,
          'isInside': false,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        batch.set(docRef, newRecord);
        batchRefs.add(docRef);
        batchOps++;
        createdCount++;

        // Add this new record to the local lookup maps so duplicate rows within the same CSV don't create multiple docs
        final newLookup = _AttendeeLookup(docRef, newRecord);
        if (cleanEmail.isNotEmpty) {
          existingByEmail[cleanEmail] = newLookup;
        }
        if (cleanName.isNotEmpty) {
          existingByName[cleanName] = newLookup;
        }
      }
    }

    // Commit any remaining operations
    if (batchOps > 0) {
      await batch.commit();
    }

    return createdCount;
  }

  /// One-time cleanup method to remove duplicate attendees for an event.
  /// 1. Fetches all documents in `events/{eventId}/attendees`.
  /// 2. Groups documents in-memory by lowercased, trimmed `name`.
  /// 3. For any name with > 1 doc:
  ///    - Keeps the one with an assigned wristband (`nfcUid != null`) or check-in history.
  ///    - If none have wristbands, keeps the first one and deletes the rest using WriteBatch.
  /// 4. Prints how many duplicate documents were deleted.
  Future<int> removeDuplicateAttendees(String eventId) async {
    final snap = await _attendees(eventId).get();
    final docs = snap.docs;

    final Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>> grouped = {};
    for (final doc in docs) {
      final name = (doc.data()['name'] as String? ?? '').trim().toLowerCase();
      if (name.isEmpty) continue;
      grouped.putIfAbsent(name, () => []).add(doc);
    }

    final toDeleteRefs = <DocumentReference<Map<String, dynamic>>>[];

    for (final entry in grouped.entries) {
      final group = entry.value;
      if (group.length <= 1) continue;

      // Find doc to keep
      QueryDocumentSnapshot<Map<String, dynamic>>? keepDoc;

      for (final doc in group) {
        final data = doc.data();
        final nfcUid = (data['nfcUid'] ?? data['wristbandId']) as String?;
        final hasWristband = nfcUid != null && nfcUid.trim().isNotEmpty;
        final hasCheckInHistory = data['lastScanTime'] != null ||
            data['lastScanGate'] != null ||
            data['lastCheckIn'] != null ||
            data['lastGate'] != null;

        if (hasWristband || hasCheckInHistory) {
          keepDoc = doc;
          break;
        }
      }

      // If none have wristbands or check-in history, keep the first one
      keepDoc ??= group.first;

      // Queue the rest for deletion
      for (final doc in group) {
        if (doc.id != keepDoc.id) {
          toDeleteRefs.add(doc.reference);
        }
      }
    }

    const chunkSize = 450;
    int deletedCount = 0;

    for (int i = 0; i < toDeleteRefs.length; i += chunkSize) {
      final chunk = toDeleteRefs.sublist(
        i,
        (i + chunkSize).clamp(0, toDeleteRefs.length),
      );
      final batch = _db.batch();
      for (final ref in chunk) {
        batch.delete(ref);
      }
      await batch.commit();
      deletedCount += chunk.length;
    }

    print('[Cleanup] Deleted $deletedCount duplicate attendee documents for event $eventId');
    debugPrint('[Cleanup] Deleted $deletedCount duplicate attendee documents for event $eventId');

    return deletedCount;
  }

  // ── UID Mapping / Pairing ───────────────────────────────────────────────────

  /// Checks if a UID is already assigned in this event.
  Future<UidMappingModel?> getUidMapping(String eventId, String nfcUid) async {
    final doc = await _uids(eventId).doc(nfcUid).get();
    if (!doc.exists) return null;
    return UidMappingModel.fromFirestore(doc);
  }

  /// Atomically pairs a wristband UID to an attendee.
  /// If [forceOverwrite] is false and the UID is already mapped to another
  /// attendee, throws a [CollisionException].
  Future<void> pairWristband({
    required String eventId,
    required String nfcUid,
    required String attendeeId,
    bool forceOverwrite = false,
  }) async {
    await _db.runTransaction((tx) async {
      final uidRef = _uids(eventId).doc(nfcUid);
      final attendeeRef = _attendees(eventId).doc(attendeeId);

      final uidSnap = await tx.get(uidRef);
      final attendeeSnap = await tx.get(attendeeRef);

      if (!attendeeSnap.exists) throw Exception('Attendee not found: $attendeeId');

      // Check collision
      if (uidSnap.exists) {
        final existingAttendeeId = uidSnap.data()!['attendeeId'] as String;
        if (existingAttendeeId != attendeeId && !forceOverwrite) {
          throw CollisionException(
            nfcUid: nfcUid,
            existingAttendeeId: existingAttendeeId,
          );
        }
        // If overwriting, clear old attendee's nfcUid
        if (existingAttendeeId != attendeeId) {
          final oldAttendeeRef = _attendees(eventId).doc(existingAttendeeId);
          tx.update(oldAttendeeRef, {'nfcUid': null, 'status': AppConstants.statusRegistered});
        }
      }

      // Clear the attendee's previous UID if they had a different one
      final currentData = attendeeSnap.data()!;
      final previousUid = currentData['nfcUid'] as String?;
      if (previousUid != null && previousUid != nfcUid) {
        final oldUidRef = _uids(eventId).doc(previousUid);
        tx.delete(oldUidRef);
      }

      // Write new mapping
      tx.set(uidRef, {'attendeeId': attendeeId});
      tx.update(attendeeRef, {
        'nfcUid': nfcUid,
        'status': AppConstants.statusClaimed,
      });
    });
  }

  // ── Gate Operations (Optimized Local-First & Offline) ─────────────────────

  /// Pre-caches attendees and UID mappings for [eventId] in the local offline cache.
  /// Also sets up an active snapshot listener so cache remains hot during gate operations.
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? preCacheAttendees(String eventId) {
    try {
      // Trigger priming fetches for local persistence cache
      _attendees(eventId).get(const GetOptions(source: Source.serverAndCache)).ignore();
      _uids(eventId).get(const GetOptions(source: Source.serverAndCache)).ignore();
      // Keep real-time sync active so cache stays fresh
      return _attendees(eventId).snapshots().listen((_) {}, onError: (_) {});
    } catch (e) {
      debugPrint('Pre-cache warning: $e');
      return null;
    }
  }

  /// Resolves an attendee from NFC UID using local-first cache lookup.
  /// If warm in device cache, resolves in <10ms without waiting for cloud network.
  Future<({DocumentReference<Map<String, dynamic>> ref, AttendeeModel attendee})?> _lookupAttendeeByNfcUid({
    required String eventId,
    required String nfcUid,
  }) async {
    // 1. Check UID mapping document in local cache
    DocumentSnapshot<Map<String, dynamic>>? uidSnap;
    final uidRef = _uids(eventId).doc(nfcUid);
    try {
      uidSnap = await uidRef.get(const GetOptions(source: Source.cache));
    } catch (_) {}

    String? attendeeId;
    if (uidSnap != null && uidSnap.exists) {
      attendeeId = uidSnap.data()?['attendeeId'] as String?;
    }

    // 2. If attendeeId found via UID map, fetch attendee doc from cache first
    if (attendeeId != null) {
      final attendeeRef = _attendees(eventId).doc(attendeeId);
      DocumentSnapshot<Map<String, dynamic>>? attendeeSnap;
      try {
        attendeeSnap = await attendeeRef.get(const GetOptions(source: Source.cache));
      } catch (_) {}

      if (attendeeSnap == null || !attendeeSnap.exists) {
        try {
          attendeeSnap = await attendeeRef.get(const GetOptions(source: Source.serverAndCache)).timeout(
            const Duration(milliseconds: 1500),
            onTimeout: () => throw TimeoutException("Attendee lookup timed out"),
          );
        } catch (_) {}
      }

      if (attendeeSnap != null && attendeeSnap.exists) {
        return (ref: attendeeRef, attendee: AttendeeModel.fromFirestore(attendeeSnap));
      }
    }

    // 3. Fallback: Search attendee collection directly by nfcUid field in local cache
    try {
      final cacheQuery = await _attendees(eventId)
          .where('nfcUid', isEqualTo: nfcUid)
          .limit(1)
          .get(const GetOptions(source: Source.cache));
      if (cacheQuery.docs.isNotEmpty) {
        final doc = cacheQuery.docs.first;
        return (ref: doc.reference, attendee: AttendeeModel.fromFirestore(doc));
      }
    } catch (_) {}

    // 4. Fallback: If UID doc wasn't in cache, try serverAndCache with 1500ms timeout
    if (attendeeId == null) {
      try {
        uidSnap = await uidRef.get(const GetOptions(source: Source.serverAndCache)).timeout(
          const Duration(milliseconds: 1500),
          onTimeout: () => throw TimeoutException("UID lookup timed out"),
        );
        if (uidSnap.exists) {
          attendeeId = uidSnap.data()?['attendeeId'] as String?;
        }
      } catch (_) {}

      if (attendeeId != null) {
        final attendeeRef = _attendees(eventId).doc(attendeeId);
        try {
          final attendeeSnap = await attendeeRef.get(const GetOptions(source: Source.serverAndCache)).timeout(
            const Duration(milliseconds: 1500),
            onTimeout: () => throw TimeoutException("Attendee lookup timed out"),
          );
          if (attendeeSnap.exists) {
            return (ref: attendeeRef, attendee: AttendeeModel.fromFirestore(attendeeSnap));
          }
        } catch (_) {}
      }
    }

    // 5. Final fallback: search attendee collection via serverAndCache with 1500ms timeout
    try {
      final serverQuery = await _attendees(eventId)
          .where('nfcUid', isEqualTo: nfcUid)
          .limit(1)
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(
            const Duration(milliseconds: 1500),
            onTimeout: () => throw TimeoutException("Lookup timed out"),
          );
      if (serverQuery.docs.isNotEmpty) {
        final doc = serverQuery.docs.first;
        return (ref: doc.reference, attendee: AttendeeModel.fromFirestore(doc));
      }
    } catch (_) {}

    return null;
  }

  /// Entry gate check-in with local-first lookup, synchronous passback check,
  /// and non-blocking background Firestore writes.
  Future<GateScanOutcome> processEntryGateScan({
    required String eventId,
    required String nfcUid,
    required String gateId,
  }) async {
    final lookup = await _lookupAttendeeByNfcUid(eventId: eventId, nfcUid: nfcUid);

    if (lookup == null) {
      // Log unknown tag in background (unawaited)
      final logRef = _scanLogs(eventId).doc(_uuid.v4());
      logRef.set(ScanLogModel(
        id: logRef.id,
        nfcUid: nfcUid,
        attendeeId: '',
        gateId: gateId,
        action: AppConstants.actionEntry,
        result: AppConstants.resultUnknownTag,
        timestamp: DateTime.now(),
      ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

      return const GateScanOutcome(result: GateTransactionResult.unknownTag);
    }

    final attendee = lookup.attendee;
    final attendeeRef = lookup.ref;

    // Synchronous passback check in Dart
    final bool passbackDetected = attendee.isInside;

    if (passbackDetected) {
      // Anti-passback: already inside. Log in background without blocking UI
      final logRef = _scanLogs(eventId).doc(_uuid.v4());
      logRef.set(ScanLogModel(
        id: logRef.id,
        nfcUid: nfcUid,
        attendeeId: attendee.id,
        gateId: gateId,
        action: AppConstants.actionEntry,
        result: AppConstants.resultDeniedPassback,
        timestamp: DateTime.now(),
        attendeeName: attendee.name,
        attendeeTier: attendee.tier,
      ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

      return GateScanOutcome(
        result: GateTransactionResult.deniedPassback,
        attendee: attendee,
        lastScanGate: attendee.lastScanGate,
        lastScanTime: attendee.lastScanTime,
      );
    }

    // Valid Entry: unawaited background local write + queued cloud sync
    final now = DateTime.now();
    attendeeRef.update({
      'status': AppConstants.statusInside,
      'isInside': true,
      'lastScanGate': gateId,
      'lastGate': gateId,
      'lastScanTime': FieldValue.serverTimestamp(),
      'lastCheckIn': FieldValue.serverTimestamp(),
    }).catchError((e) => debugPrint("Queued offline write: $e"));

    final logRef = _scanLogs(eventId).doc(_uuid.v4());
    logRef.set(ScanLogModel(
      id: logRef.id,
      nfcUid: nfcUid,
      attendeeId: attendee.id,
      gateId: gateId,
      action: AppConstants.actionEntry,
      result: AppConstants.resultPass,
      timestamp: now,
      attendeeName: attendee.name,
      attendeeTier: attendee.tier,
    ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

    return GateScanOutcome(
      result: GateTransactionResult.pass,
      attendee: attendee.copyWith(
        status: AppConstants.statusInside,
        lastScanGate: gateId,
        lastScanTime: now,
      ),
    );
  }

  /// Exit gate check-out with local-first lookup, synchronous passback check,
  /// and non-blocking background Firestore writes.
  Future<GateScanOutcome> processExitGateScan({
    required String eventId,
    required String nfcUid,
    required String gateId,
  }) async {
    final lookup = await _lookupAttendeeByNfcUid(eventId: eventId, nfcUid: nfcUid);

    if (lookup == null) {
      final logRef = _scanLogs(eventId).doc(_uuid.v4());
      logRef.set(ScanLogModel(
        id: logRef.id,
        nfcUid: nfcUid,
        attendeeId: '',
        gateId: gateId,
        action: AppConstants.actionExit,
        result: AppConstants.resultUnknownTag,
        timestamp: DateTime.now(),
      ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

      return const GateScanOutcome(result: GateTransactionResult.unknownTag);
    }

    final attendee = lookup.attendee;
    final attendeeRef = lookup.ref;

    // Synchronous passback check: already outside
    final bool alreadyOutside = !attendee.isInside;

    if (alreadyOutside) {
      final logRef = _scanLogs(eventId).doc(_uuid.v4());
      logRef.set(ScanLogModel(
        id: logRef.id,
        nfcUid: nfcUid,
        attendeeId: attendee.id,
        gateId: gateId,
        action: AppConstants.actionExit,
        result: AppConstants.resultDeniedPassback,
        timestamp: DateTime.now(),
        attendeeName: attendee.name,
        attendeeTier: attendee.tier,
      ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

      return GateScanOutcome(
        result: GateTransactionResult.alreadyOutside,
        attendee: attendee,
        lastScanGate: attendee.lastScanGate,
        lastScanTime: attendee.lastScanTime,
      );
    }

    // Valid Exit: unawaited background local write + queued cloud sync
    final now = DateTime.now();
    attendeeRef.update({
      'status': AppConstants.statusOutside,
      'isInside': false,
      'lastScanGate': gateId,
      'lastGate': gateId,
      'lastScanTime': FieldValue.serverTimestamp(),
      'lastCheckIn': FieldValue.serverTimestamp(),
    }).catchError((e) => debugPrint("Queued offline write: $e"));

    final logRef = _scanLogs(eventId).doc(_uuid.v4());
    logRef.set(ScanLogModel(
      id: logRef.id,
      nfcUid: nfcUid,
      attendeeId: attendee.id,
      gateId: gateId,
      action: AppConstants.actionExit,
      result: AppConstants.resultPass,
      timestamp: now,
      attendeeName: attendee.name,
      attendeeTier: attendee.tier,
    ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

    return GateScanOutcome(
      result: GateTransactionResult.pass,
      attendee: attendee.copyWith(
        status: AppConstants.statusOutside,
        lastScanGate: gateId,
        lastScanTime: now,
      ),
    );
  }

  // ── Manual check-in fallback (Local-First & Offline) ───────────────────────

  Future<GateScanOutcome> manualEntryCheckIn({
    required String eventId,
    required String attendeeId,
    required String gateId,
  }) async {
    final attendeeRef = _attendees(eventId).doc(attendeeId);
    DocumentSnapshot<Map<String, dynamic>>? attendeeSnap;

    try {
      attendeeSnap = await attendeeRef.get(const GetOptions(source: Source.cache));
    } catch (_) {}

    if (attendeeSnap == null || !attendeeSnap.exists) {
      try {
        attendeeSnap = await attendeeRef.get(const GetOptions(source: Source.serverAndCache)).timeout(
          const Duration(milliseconds: 1500),
          onTimeout: () => throw TimeoutException("Attendee lookup timed out"),
        );
      } catch (_) {}
    }

    if (attendeeSnap == null || !attendeeSnap.exists) {
      return const GateScanOutcome(result: GateTransactionResult.unknownTag);
    }

    final attendee = AttendeeModel.fromFirestore(attendeeSnap);

    if (attendee.isInside) {
      return GateScanOutcome(
        result: GateTransactionResult.deniedPassback,
        attendee: attendee,
        lastScanGate: attendee.lastScanGate,
        lastScanTime: attendee.lastScanTime,
      );
    }

    final now = DateTime.now();
    attendeeRef.update({
      'status': AppConstants.statusInside,
      'isInside': true,
      'lastScanGate': gateId,
      'lastGate': gateId,
      'lastScanTime': FieldValue.serverTimestamp(),
      'lastCheckIn': FieldValue.serverTimestamp(),
    }).catchError((e) => debugPrint("Queued offline write: $e"));

    final logRef = _scanLogs(eventId).doc(_uuid.v4());
    logRef.set(ScanLogModel(
      id: logRef.id,
      nfcUid: attendee.nfcUid ?? 'MANUAL',
      attendeeId: attendeeId,
      gateId: gateId,
      action: AppConstants.actionEntry,
      result: AppConstants.resultPass,
      timestamp: now,
      attendeeName: attendee.name,
      attendeeTier: attendee.tier,
    ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));

    return GateScanOutcome(
      result: GateTransactionResult.pass,
      attendee: attendee.copyWith(
        status: AppConstants.statusInside,
        lastScanGate: gateId,
        lastScanTime: now,
      ),
    );
  }

  /// Manual check-in / check-out override for Desktop / Web admin dashboard.
  Future<void> updateAttendeeStatus({
    required String eventId,
    required String attendeeId,
    required String status,
    String gateId = 'ADMIN_DESKTOP',
  }) async {
    final now = DateTime.now();
    final attendeeRef = _attendees(eventId).doc(attendeeId);
    DocumentSnapshot<Map<String, dynamic>>? snap;
    try {
      snap = await attendeeRef.get(const GetOptions(source: Source.cache));
    } catch (_) {}

    if (snap == null || !snap.exists) {
      try {
        snap = await attendeeRef.get(const GetOptions(source: Source.serverAndCache)).timeout(
          const Duration(milliseconds: 1500),
          onTimeout: () => throw TimeoutException("Attendee lookup timed out"),
        );
      } catch (_) {}
    }

    if (snap == null || !snap.exists) return;
    final attendee = AttendeeModel.fromFirestore(snap);
    final bool isInside = status == AppConstants.statusInside;

    attendeeRef.update({
      'status': status,
      'isInside': isInside,
      'lastScanGate': gateId,
      'lastGate': gateId,
      'lastScanTime': FieldValue.serverTimestamp(),
      'lastCheckIn': FieldValue.serverTimestamp(),
    }).catchError((e) => debugPrint("Queued offline write: $e"));

    final action = isInside ? AppConstants.actionEntry : AppConstants.actionExit;

    final logRef = _scanLogs(eventId).doc(_uuid.v4());
    logRef.set(ScanLogModel(
      id: logRef.id,
      nfcUid: attendee.nfcUid ?? 'MANUAL_OVERRIDE',
      attendeeId: attendeeId,
      gateId: gateId,
      action: action,
      result: AppConstants.resultPass,
      timestamp: now,
      attendeeName: attendee.name,
      attendeeTier: attendee.tier,
    ).toFirestore()).catchError((e) => debugPrint("Queued offline log: $e"));
  }

  // ── Scan Logs ────────────────────────────────────────────────────────────

  Stream<List<ScanLogModel>> watchRecentScanLogs(String eventId, {int limit = 50}) {
    return _scanLogs(eventId)
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ScanLogModel.fromFirestore(d)).toList());
  }

  // ── Dashboard aggregates ─────────────────────────────────────────────────

  Stream<Map<String, int>> watchDashboardCounts(String eventId) {
    return _attendees(eventId).snapshots().map((snap) {
      int registered = 0, claimed = 0, inside = 0, outside = 0;
      for (final doc in snap.docs) {
        final status = doc.data()['status'] as String? ?? '';
        switch (status) {
          case 'REGISTERED':
            registered++;
            break;
          case 'CLAIMED':
            claimed++;
            break;
          case 'INSIDE':
            inside++;
            break;
          case 'OUTSIDE':
            outside++;
            break;
        }
      }
      return {
        'registered': registered,
        'claimed': claimed,
        'inside': inside,
        'outside': outside,
        'total': snap.size,
      };
    });
  }

  // ── Attendee search ──────────────────────────────────────────────────────

  Future<List<AttendeeModel>> searchAttendees(
    String eventId,
    String query, {
    int limit = 20,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];

    // Firestore doesn't support full-text search natively.
    // We fetch all and filter client-side (acceptable for 600 attendees).
    final snap = await _attendees(eventId).get();
    return snap.docs
        .map((d) => AttendeeModel.fromFirestore(d))
        .where((a) =>
            a.name.toLowerCase().contains(q) ||
            a.email.toLowerCase().contains(q))
        .take(limit)
        .toList();
  }
}

// ── Custom Exceptions ──────────────────────────────────────────────────────

class CollisionException implements Exception {
  final String nfcUid;
  final String existingAttendeeId;

  const CollisionException({
    required this.nfcUid,
    required this.existingAttendeeId,
  });

  @override
  String toString() =>
      'CollisionException: UID $nfcUid already assigned to attendee $existingAttendeeId';
}
