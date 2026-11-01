import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/models/event_model.dart';
import 'package:stile/services/firestore_service.dart';

final eventsStreamProvider = StreamProvider<List<EventModel>>((ref) {
  return FirestoreService.instance.watchEvents();
});

final selectedEventIdProvider = StateProvider<String?>((ref) => null);

final selectedEventProvider = Provider<EventModel?>((ref) {
  final eventId = ref.watch(selectedEventIdProvider);
  if (eventId == null) return null;
  final events = ref.watch(eventsStreamProvider).valueOrNull;
  if (events == null || events.isEmpty) return null;
  try {
    return events.firstWhere((e) => e.id == eventId);
  } catch (_) {
    return events.first;
  }
});
