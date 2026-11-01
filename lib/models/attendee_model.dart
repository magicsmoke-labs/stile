import 'package:cloud_firestore/cloud_firestore.dart';

class AttendeeModel {
  final String id;
  final String name;
  final String email;
  final String tier;
  final String? nfcUid;
  final String? ticketId;
  final String status;
  final String? lastScanGate;
  final DateTime? lastScanTime;
  final DateTime? createdAt;
  final Map<String, dynamic> customMetadata;

  const AttendeeModel({
    required this.id,
    required this.name,
    required this.email,
    required this.tier,
    this.nfcUid,
    this.ticketId,
    required this.status,
    this.lastScanGate,
    this.lastScanTime,
    this.createdAt,
    this.customMetadata = const {},
  });

  bool get isInside => status == 'INSIDE';

  factory AttendeeModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    final rawStatus = data['status'] as String?;
    final isInsideBool = data['isInside'] as bool?;
    final resolvedStatus = rawStatus ?? (isInsideBool == true ? 'INSIDE' : 'REGISTERED');

    return AttendeeModel(
      id: doc.id,
      name: data['name'] as String? ?? '',
      email: data['email'] as String? ?? '',
      tier: data['tier'] as String? ?? 'General',
      nfcUid: (data['nfcUid'] ?? data['wristbandId']) as String?,
      ticketId: (data['ticketId'] ?? data['id']) as String?,
      status: resolvedStatus,
      lastScanGate: (data['lastScanGate'] ?? data['lastGate']) as String?,
      lastScanTime: ((data['lastScanTime'] ?? data['lastCheckIn']) as Timestamp?)?.toDate(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      customMetadata: (data['customMetadata'] as Map<String, dynamic>?) ?? {},
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'name': name,
      'email': email,
      'tier': tier,
      'nfcUid': nfcUid,
      'ticketId': ticketId,
      'status': status,
      'isInside': isInside,
      'lastScanGate': lastScanGate,
      'lastScanTime': lastScanTime != null ? Timestamp.fromDate(lastScanTime!) : null,
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : null,
      'customMetadata': customMetadata,
    };
  }

  AttendeeModel copyWith({
    String? id,
    String? name,
    String? email,
    String? tier,
    Object? nfcUid = _sentinel,
    Object? ticketId = _sentinel,
    String? status,
    Object? lastScanGate = _sentinel,
    Object? lastScanTime = _sentinel,
    Object? createdAt = _sentinel,
    Map<String, dynamic>? customMetadata,
  }) {
    return AttendeeModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      tier: tier ?? this.tier,
      nfcUid: nfcUid == _sentinel ? this.nfcUid : nfcUid as String?,
      ticketId: ticketId == _sentinel ? this.ticketId : ticketId as String?,
      status: status ?? this.status,
      lastScanGate: lastScanGate == _sentinel ? this.lastScanGate : lastScanGate as String?,
      lastScanTime: lastScanTime == _sentinel ? this.lastScanTime : lastScanTime as DateTime?,
      createdAt: createdAt == _sentinel ? this.createdAt : createdAt as DateTime?,
      customMetadata: customMetadata ?? this.customMetadata,
    );
  }

  static const Object _sentinel = Object();
}
