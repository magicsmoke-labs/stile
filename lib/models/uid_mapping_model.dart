import 'package:cloud_firestore/cloud_firestore.dart';

class UidMappingModel {
  final String nfcUid;
  final String attendeeId;

  const UidMappingModel({
    required this.nfcUid,
    required this.attendeeId,
  });

  factory UidMappingModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return UidMappingModel(
      nfcUid: doc.id,
      attendeeId: data['attendeeId'] as String,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {'attendeeId': attendeeId};
  }
}
