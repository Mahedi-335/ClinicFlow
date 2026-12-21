import '../api/clinicflow_api_client.dart' show asMapList;
import '../models/models.dart';
import 'session.dart';

/// Waiting-room display selection: which facility and (optionally)
/// which doctor's queue the public screen shows. Chosen in one
/// place only — the Queue screen's display settings card. Live:
/// persisted on this device. Demo: memory only, never stored, so a
/// demo choice can never leak into a live session.
class DisplaySelection {
  const DisplaySelection({this.facilityId, this.practitionerId});

  final String? facilityId;

  /// Null means every doctor at the facility.
  final String? practitionerId;
}

class DisplaySettingsStore {
  DisplaySettingsStore(this.store);

  final KeyValueStore store;

  Future<DisplaySelection> load() async => DisplaySelection(
        facilityId: await store.read(StorageKeys.displayFacilityId),
        practitionerId: await store.read(StorageKeys.displayPractitionerId),
      );

  Future<void> save(DisplaySelection selection) async {
    final facilityId = selection.facilityId;
    if (facilityId == null) {
      await store.delete(StorageKeys.displayFacilityId);
    } else {
      await store.write(StorageKeys.displayFacilityId, facilityId);
    }
    final practitionerId = selection.practitionerId;
    if (practitionerId == null) {
      await store.delete(StorageKeys.displayPractitionerId);
    } else {
      await store.write(StorageKeys.displayPractitionerId, practitionerId);
    }
  }
}

/// One doctor's queue as the public screen may show it: token
/// numbers, doctor and room only. Patient names, phone numbers and
/// clinical data are never part of this model.
class DisplayQueueView {
  const DisplayQueueView({
    required this.practitionerName,
    required this.roomName,
    required this.nowServing,
    required this.called,
    required this.waiting,
  });

  final String practitionerName;
  final String roomName;
  final String? nowServing;
  final List<String> called;
  final List<String> waiting;

  bool get isEmpty => nowServing == null && called.isEmpty && waiting.isEmpty;
}

/// Parse the backend privacy-safe payload
/// (`GET /queues/display?facilityId=&practitionerId=`).
List<DisplayQueueView> displayViewsFromPayload(Map<String, dynamic> payload) {
  return [
    for (final queue in asMapList(payload['queues']))
      DisplayQueueView(
        practitionerName: '${queue['practitionerName'] ?? ''}'.trim(),
        roomName: '${queue['roomName'] ?? ''}'.trim(),
        nowServing: queue['nowServing']?.toString(),
        called: [
          for (final token in (queue['called'] as List? ?? const [])) '$token',
        ],
        waiting: [
          for (final entry in asMapList(queue['waiting']))
            '${entry['tokenNumber'] ?? ''}',
        ],
      ),
  ];
}

/// Demo equivalent: group demo entries by doctor, optionally
/// filtered to one doctor. Only token/doctor/room survive.
List<DisplayQueueView> demoDisplayViews(
  List<QueueEntry> entries, {
  String? practitionerName,
}) {
  final visible = entries.where(
    (e) =>
        e.status == QueueStatus.serving ||
        e.status == QueueStatus.called ||
        e.status == QueueStatus.waiting ||
        e.status == QueueStatus.skipped,
  );
  final byDoctor = <String, List<QueueEntry>>{};
  for (final entry in visible) {
    if (practitionerName != null &&
        entry.practitionerName != practitionerName) {
      continue;
    }
    byDoctor.putIfAbsent(entry.practitionerName, () => []).add(entry);
  }
  return [
    for (final group in byDoctor.entries)
      DisplayQueueView(
        practitionerName: group.key,
        roomName: group.value.first.room,
        nowServing: group.value
            .where((e) => e.status == QueueStatus.serving)
            .map((e) => e.token)
            .firstOrNull,
        called: [
          for (final e in group.value)
            if (e.status == QueueStatus.called) e.token,
        ],
        waiting: [
          for (final e in group.value)
            if (e.status == QueueStatus.waiting ||
                e.status == QueueStatus.skipped)
              e.token,
        ],
      ),
  ];
}
