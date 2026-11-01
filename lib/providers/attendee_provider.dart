import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/models/attendee_model.dart';
import 'package:stile/services/firestore_service.dart';

final attendeesStreamProvider = StreamProvider.family<List<AttendeeModel>, String>(
  (ref, eventId) => FirestoreService.instance.watchAttendees(eventId),
);

final attendeeSearchQueryProvider = StateProvider<String>((ref) => '');

final filteredAttendeesProvider = Provider.family<List<AttendeeModel>, String>(
  (ref, eventId) {
    final query = ref.watch(attendeeSearchQueryProvider).toLowerCase().trim();
    final attendees = ref.watch(attendeesStreamProvider(eventId)).valueOrNull ?? [];

    final list = query.isEmpty
        ? List<AttendeeModel>.from(attendees)
        : attendees
            .where((a) =>
                a.name.toLowerCase().contains(query) ||
                a.email.toLowerCase().contains(query))
            .toList();

    list.sort((a, b) {
      final aPaired = a.nfcUid != null && a.nfcUid!.trim().isNotEmpty;
      final bPaired = b.nfcUid != null && b.nfcUid!.trim().isNotEmpty;

      // 1. Attendees without wristbands appear FIRST
      if (!aPaired && bPaired) return -1;
      if (aPaired && !bPaired) return 1;

      // 2. Unpaired group: sort by createdAt descending, fallback to name alphabetically
      if (!aPaired && !bPaired) {
        if (a.createdAt != null && b.createdAt != null) {
          final dateComp = b.createdAt!.compareTo(a.createdAt!);
          if (dateComp != 0) return dateComp;
        } else if (a.createdAt != null && b.createdAt == null) {
          return -1;
        } else if (a.createdAt == null && b.createdAt != null) {
          return 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }

      // 3. Paired group: sort alphabetically by name
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return list;
  },
);

final selectedAttendeeProvider = StateProvider<AttendeeModel?>((ref) => null);
