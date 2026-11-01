import 'package:cloud_firestore/cloud_firestore.dart';

class ScanLogModel {
  final String id;
  final String nfcUid;
  final String attendeeId;
  final String gateId;
  final String action;
  final String result;
  final DateTime timestamp;
  final String? attendeeName;
  final String? attendeeTier;

  const ScanLogModel({
    required this.id,
    required this.nfcUid,
    required this.attendeeId,
    required this.gateId,
    required this.action,
    required this.result,
    required this.timestamp,
    this.attendeeName,
    this.attendeeTier,
  });

  factory ScanLogModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return ScanLogModel(
      id: doc.id,
      nfcUid: data['nfcUid'] as String? ?? '',
      attendeeId: data['attendeeId'] as String? ?? '',
      gateId: data['gateId'] as String? ?? '',
      action: data['action'] as String? ?? '',
      result: data['result'] as String? ?? '',
      timestamp: (data['timestamp'] as Timestamp).toDate(),
      attendeeName: data['attendeeName'] as String?,
      attendeeTier: data['attendeeTier'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'nfcUid': nfcUid,
      'attendeeId': attendeeId,
      'gateId': gateId,
      'action': action,
      'result': result,
      'timestamp': Timestamp.fromDate(timestamp),
      'attendeeName': attendeeName,
      'attendeeTier': attendeeTier,
    };
  }
}
