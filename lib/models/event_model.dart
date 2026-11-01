import 'package:cloud_firestore/cloud_firestore.dart';

class EventModel {
  final String id;
  final String name;
  final String? description;
  final DateTime createdAt;
  final int totalWristbands;

  const EventModel({
    required this.id,
    required this.name,
    this.description,
    required this.createdAt,
    this.totalWristbands = 600,
  });

  factory EventModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return EventModel(
      id: doc.id,
      name: data['name'] as String? ?? 'Unnamed Event',
      description: data['description'] as String?,
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      totalWristbands: data['totalWristbands'] as int? ?? 600,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'name': name,
      'description': description,
      'createdAt': Timestamp.fromDate(createdAt),
      'totalWristbands': totalWristbands,
    };
  }
}
