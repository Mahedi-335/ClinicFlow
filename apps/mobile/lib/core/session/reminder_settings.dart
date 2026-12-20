import 'session.dart';

/// Appointment reminder timing, chosen once in More > Settings (the
/// one owner place) and sent with every booking, confirm and
/// reschedule as `reminderOffsetsMinutes`. Stored on this device
/// only; the backend schedules one reminder per offset.
enum ReminderPreset {
  dayAndTwoHours('day_and_2h', [24 * 60, 2 * 60]),
  dayOnly('day_only', [24 * 60]),
  twoHoursOnly('2h_only', [2 * 60]),
  twoDaysDayAndTwoHours('2d_day_2h', [48 * 60, 24 * 60, 2 * 60]),
  none('none', []);

  const ReminderPreset(this.storageId, this.offsetsMinutes);

  final String storageId;

  /// Minutes before the appointment start; empty means no reminder.
  final List<int> offsetsMinutes;

  String get labelKey => switch (this) {
        ReminderPreset.dayAndTwoHours => 'reminder_preset_day_2h',
        ReminderPreset.dayOnly => 'reminder_preset_day',
        ReminderPreset.twoHoursOnly => 'reminder_preset_2h',
        ReminderPreset.twoDaysDayAndTwoHours => 'reminder_preset_2d_day_2h',
        ReminderPreset.none => 'reminder_preset_none',
      };

  static ReminderPreset fromStorageId(String? id) => values.firstWhere(
        (preset) => preset.storageId == id,
        orElse: () => ReminderPreset.dayAndTwoHours,
      );
}

/// Persists the chosen preset in the existing secure key/value store
/// (Android Keystore-backed in live mode). Demo mode never reads or
/// writes it: the demo choice stays in memory, clearly labelled.
class ReminderSettingsStore {
  ReminderSettingsStore(this.store);

  final KeyValueStore store;

  Future<ReminderPreset> load() async => ReminderPreset.fromStorageId(
        await store.read(StorageKeys.reminderPreset),
      );

  Future<void> save(ReminderPreset preset) =>
      store.write(StorageKeys.reminderPreset, preset.storageId);
}
