import 'dart:async';

import 'package:get/get.dart';

import '../api/clinicflow_api_client.dart';
import '../api/queue_socket.dart';
import '../models/models.dart';
import '../repositories/api_repositories.dart';
import '../repositories/repositories.dart';
import 'display_settings.dart';
import 'reminder_settings.dart';
import 'session.dart';

/// Live data hub: loads role-permitted lists from the API, caches
/// last-known dashboard/queue/patients for offline display, tracks
/// connectivity from real request outcomes, subscribes to the queue
/// WebSocket, and retries safe queued actions (check-in/payment with
/// idempotency keys). In demo mode screens use [DemoClinicData].
class ClinicData extends GetxController {
  ClinicData(this.session)
      : repositories = ApiRepositories(session.client),
        drafts = DraftStore(session.store),
        cache = CacheStore(session.store);

  final SessionController session;
  final ApiRepositories repositories;
  final DraftStore drafts;
  final CacheStore cache;
  late final ReminderSettingsStore _reminderSettings =
      ReminderSettingsStore(session.store);

  /// Reminder timing chosen in More > Settings (its one owner
  /// place). Live: persisted on this device and sent with booking,
  /// confirm and reschedule. Demo: memory only, never stored.
  final reminderPreset = ReminderPreset.dayAndTwoHours.obs;
  bool _reminderPresetLoaded = false;

  /// Load the stored preset once (live only). Demo keeps the
  /// in-memory choice and never reads the live stored value.
  Future<void> ensureReminderPresetLoaded() async {
    if (!isLive || _reminderPresetLoaded) return;
    try {
      reminderPreset.value = await _reminderSettings.load();
    } catch (_) {
      // Unreadable storage falls back to the 24h + 2h default.
    }
    _reminderPresetLoaded = true;
  }

  Future<void> selectReminderPreset(ReminderPreset preset) async {
    reminderPreset.value = preset;
    _reminderPresetLoaded = true;
    if (isLive) await _reminderSettings.save(preset);
  }

  /// Waiting-room display selection (owner: Queue screen settings
  /// card only). Independent of the active facility switcher: a
  /// wall screen can show another branch/doctor than the one this
  /// device is working in. Live: persisted on this device. Demo:
  /// memory only, labelled in the UI, never stored.
  late final DisplaySettingsStore _displaySettings =
      DisplaySettingsStore(session.store);
  final displayFacilityId = RxnString();
  final displayPractitionerId = RxnString();
  bool _displaySelectionLoaded = false;

  DisplaySelection get displaySelection => DisplaySelection(
        facilityId: displayFacilityId.value,
        practitionerId: displayPractitionerId.value,
      );

  Future<void> ensureDisplaySelectionLoaded() async {
    if (!isLive || _displaySelectionLoaded) return;
    try {
      final stored = await _displaySettings.load();
      displayFacilityId.value = stored.facilityId;
      displayPractitionerId.value = stored.practitionerId;
    } catch (_) {
      // Unreadable storage falls back to the active facility.
    }
    _displaySelectionLoaded = true;
  }

  Future<void> selectDisplay({
    required String? facilityId,
    required String? practitionerId,
  }) async {
    displayFacilityId.value = facilityId;
    displayPractitionerId.value = practitionerId;
    _displaySelectionLoaded = true;
    if (isLive) await _displaySettings.save(displaySelection);
  }

  final online = true.obs;
  final loading = false.obs;
  final error = RxnString();
  final queueConnection = QueueConnection.disconnected.obs;
  final pendingCount = 0.obs;

  final patients = <Patient>[].obs;
  final appointments = <Appointment>[].obs;
  final queue = <QueueEntry>[].obs;
  final invoices = <Invoice>[].obs;
  final diagnosticOrders = <DiagnosticOrder>[].obs;
  final practitioners = <PractitionerOption>[].obs;
  final notifications = <AppNotification>[].obs;

  /// Last notification-centre load error, so the centre can show its
  /// own error + retry state instead of an empty list.
  final notificationsError = RxnString();
  final notificationsLoading = false.obs;
  final dashboard = <String, dynamic>{}.obs;
  final queueDisplay = <String, dynamic>{}.obs;

  QueueSocketService? _socket;
  StreamSubscription<QueueUpdate>? _socketSub;
  StreamSubscription<QueueConnection>? _statusSub;

  bool get isLive => session.isLive;
  bool get isDemo => session.isDemo;
  String? get facilityId => session.facilityId;

  /// Active facility as an observable, so the More > Settings
  /// switcher (its one owner place) re-renders on switch. Synced
  /// from the session on start and on every accepted switch.
  final activeFacilityId = RxnString();

  /// Bumped on every accepted facility switch. Screens that load
  /// per-facility data outside [loadAll] can watch this to reload;
  /// dashboard/queue/lists are refreshed by [switchFacility] itself.
  final facilityRevision = 0.obs;

  void _syncActiveFacility() => activeFacilityId.value = session.facilityId;

  /// Switch the active facility (owner: More > Settings only).
  ///
  /// Live: the session refuses facilities outside the user's grants
  /// and persists accepted choices in secure storage. Facility-
  /// scoped lists are cleared first so the previous facility's
  /// patients/queue/dashboard never show under the new one, then
  /// everything reloads for the new facility (permission checks in
  /// [loadAll] re-run against the new facility's grants) and the
  /// queue socket re-subscribes to it. Demo: memory-only switch,
  /// labelled in the UI, no network.
  /// Returns false when refused or already active.
  Future<bool> switchFacility(String id) async {
    if (id == session.facilityId) return false;
    if (!await session.selectFacility(id)) return false;
    _syncActiveFacility();
    facilityRevision.value++;
    if (!isLive) return true;
    patients.clear();
    appointments.clear();
    queue.clear();
    invoices.clear();
    diagnosticOrders.clear();
    dashboard.clear();
    queueDisplay.clear();
    error.value = null;
    await stop();
    await loadAll();
    await _connectSocket();
    return true;
  }

  Future<void> start() async {
    if (!isLive) {
      // DEMO_MODE build: same demo default branch as Explore demo.
      session.facilityId ??= 'demo-fac-main';
    }
    _syncActiveFacility();
    if (!isLive) {
      // Demo never shows the live stored reminder choice.
      reminderPreset.value = ReminderPreset.dayAndTwoHours;
      _reminderPresetLoaded = false;
      // Demo session: drop any live lists/socket first so no live
      // patient data can show behind demo screens, then stay
      // completely offline (demo repositories only).
      await clearSessionState();
      // Demo display selection: memory only, demo main branch.
      displayFacilityId.value = 'demo-fac-main';
      displayPractitionerId.value = null;
      return;
    }
    await ensureReminderPresetLoaded();
    await ensureDisplaySelectionLoaded();
    await _restoreCache();
    await loadAll();
    await _connectSocket();
    await retryPending();
  }

  /// Clear every live list and disconnect the queue socket. Used on
  /// demo entry/exit and sign-out; demo data lives in
  /// [DemoClinicData], never here.
  Future<void> clearSessionState() async {
    await stop();
    patients.clear();
    appointments.clear();
    queue.clear();
    invoices.clear();
    diagnosticOrders.clear();
    practitioners.clear();
    notifications.clear();
    notificationsError.value = null;
    reminderPreset.value = ReminderPreset.dayAndTwoHours;
    _reminderPresetLoaded = false;
    displayFacilityId.value = null;
    displayPractitionerId.value = null;
    _displaySelectionLoaded = false;
    dashboard.clear();
    queueDisplay.clear();
    error.value = null;
    online.value = true;
    pendingCount.value = 0;
    queueConnection.value = QueueConnection.disconnected;
    loading.value = false;
    _syncActiveFacility();
  }

  Future<void> stop() async {
    await _socketSub?.cancel();
    await _statusSub?.cancel();
    _socketSub = null;
    _statusSub = null;
    await _socket?.disconnect();
    _socket = null;
  }

  Future<void> _connectSocket() async {
    final facility = facilityId;
    if (facility == null) return;
    _socket ??= QueueSocketService(
      config: session.config,
      accessTokenProvider: () => session.accessToken,
    );
    _statusSub ??= _socket!.statusStream.listen((s) {
      queueConnection.value = s;
      if (s == QueueConnection.connected) online.value = true;
    });
    _socketSub ??= _socket!.updates.listen((_) {
      // Live queue change: refresh queue + appointments + display.
      unawaited(
        _guard(() async {
          await _loadQueue();
          await _loadAppointments();
        }),
      );
    });
    await _socket!.connect(facilityId: facility);
  }

  // Cache is keyed by facility: another facility's last-known
  // patients/dashboard must never restore under the active one.
  String _cacheKey(String name) => '$name.${facilityId ?? 'none'}';

  Future<void> _restoreCache() async {
    try {
      final cachedPatients = await cache.loadJson(_cacheKey('patients'));
      if (cachedPatients is List) {
        patients.assignAll([
          for (final p in asMapList(cachedPatients)) patientFromJson(p),
        ]);
      }
      final cachedDashboard = await cache.loadJson(_cacheKey('dashboard'));
      if (cachedDashboard is Map) {
        dashboard.assignAll(asMap(cachedDashboard));
      }
    } catch (_) {
      // Cache is best-effort offline help, never a blocker.
    }
  }

  Future<T?> _guard<T>(Future<T> Function() run) async {
    // Demo: live loaders are no-ops (the API client also hard-blocks).
    if (!isLive) return null;
    try {
      final result = await run();
      online.value = true;
      error.value = null;
      return result;
    } on ApiException catch (e) {
      if (e.isNetwork) online.value = false;
      error.value = e.message;
      return null;
    } catch (e) {
      error.value = '$e';
      return null;
    }
  }

  Future<void> loadAll() async {
    if (!isLive) return;
    loading.value = true;
    try {
      await Future.wait([
        if (session.can('patients.read')) _loadPatients(''),
        if (session.canAny(['appointments.manage', 'queue.manage']))
          _loadAppointments(),
        if (session.canAny(['queue.manage', 'appointments.manage']))
          _loadQueue(),
        if (session
            .canAny(['billing.create', 'payments.record', 'refunds.approve']))
          _loadInvoices(),
        if (session.canAny([
          'diagnostics.order',
          'diagnostics.result.enter',
          'diagnostics.result.authorize',
          'encounters.read',
        ]))
          _loadDiagnostics(),
        if (session.can('reports.read')) _loadDashboard(),
        _loadPractitioners(),
        _loadNotifications(),
      ]);
    } finally {
      loading.value = false;
    }
  }

  Future<void> _loadPatients(String query) => _guard(() async {
        final result =
            await repositories.searchPatients(query, facilityId: facilityId);
        patients.assignAll(result);
        await cache.saveJson(_cacheKey('patients'), [
          for (final p in result)
            {
              'id': p.id,
              'patientNumber': p.patientNumber,
              'fullName': p.name,
              'phone': p.phone,
              'dateOfBirth': p.dateOfBirth,
              'version': p.version,
            },
        ]);
      });

  Future<void> searchPatients(String query) => _loadPatients(query);

  Future<void> _loadAppointments() => _guard(() async {
        appointments.assignAll(
          await repositories.appointments(facilityId: facilityId),
        );
      });

  Future<void> _loadQueue() => _guard(() async {
        queue.assignAll(
          await repositories.queueEntries(facilityId: facilityId),
        );
        queueDisplay.assignAll(
          await repositories.queueDisplay(facilityId: facilityId),
        );
        await cache.saveJson(_cacheKey('queue'), [
          for (final e in queue)
            {'id': e.id, 'token': e.token, 'status': e.status.name},
        ]);
      });

  Future<void> _loadInvoices() => _guard(() async {
        invoices.assignAll(
          await repositories.invoices(facilityId: facilityId),
        );
      });

  Future<void> _loadDiagnostics() => _guard(() async {
        diagnosticOrders.assignAll(await repositories.diagnosticOrders());
      });

  Future<void> _loadDashboard() => _guard(() async {
        final result = await repositories.dashboard(facilityId: facilityId);
        dashboard.assignAll(result);
        await cache.saveJson(_cacheKey('dashboard'), result);
      });

  Future<void> _loadPractitioners() => _guard(() async {
        practitioners.assignAll(await repositories.practitioners());
      });

  Future<void> _loadNotifications() async {
    if (!isLive) return;
    notificationsLoading.value = true;
    try {
      notifications.assignAll(await repositories.notifications());
      notificationsError.value = null;
      online.value = true;
    } on ApiException catch (e) {
      if (e.isNetwork) online.value = false;
      notificationsError.value = e.message;
    } catch (e) {
      notificationsError.value = '$e';
    } finally {
      notificationsLoading.value = false;
    }
  }

  Future<void> refreshNotifications() => _loadNotifications();

  void _replaceNotification(AppNotification updated) {
    final i = notifications.indexWhere((n) => n.id == updated.id);
    if (i >= 0) notifications[i] = updated;
  }

  /// Throws [ApiException] so the centre can show the real error;
  /// the list only changes after the backend confirms.
  Future<void> markNotificationRead(String id) async {
    _replaceNotification(await repositories.markNotificationRead(id));
  }

  Future<void> retryNotification(String id) async {
    _replaceNotification(await repositories.retryNotification(id));
  }

  Future<void> refreshQueue() => _loadQueue();
  Future<void> refreshAppointments() => _loadAppointments();
  Future<void> refreshInvoices() => _loadInvoices();
  Future<void> refreshDiagnostics() => _loadDiagnostics();
  Future<void> refreshDashboard() => _loadDashboard();

  // Safe queued actions ------------------------------------------------
  // Only check-in and payment are queued offline, both idempotent on
  // the backend (payment carries an idempotency key; duplicate
  // check-in is rejected server-side). Everything else fails clearly.
  Future<List<Map<String, dynamic>>> _pending() async {
    final raw = await drafts.load('pending-actions');
    return asMapList(raw?['actions']);
  }

  Future<void> _savePending(List<Map<String, dynamic>> actions) async {
    pendingCount.value = actions.length;
    await drafts.save('pending-actions', {'actions': actions});
  }

  Future<void> enqueuePending(Map<String, dynamic> action) async {
    // Demo actions never queue into the live pending store.
    if (!isLive) return;
    final actions = await _pending();
    actions.add(action);
    await _savePending(actions);
  }

  Future<void> retryPending() async {
    if (!isLive) return;
    final actions = await _pending();
    if (actions.isEmpty) {
      pendingCount.value = 0;
      return;
    }
    final remaining = <Map<String, dynamic>>[];
    for (final action in actions) {
      try {
        switch (action['kind']) {
          case 'check-in':
            await repositories.appointmentAction(
              '${action['appointmentId']}',
              'check-in',
            );
          case 'payment':
            await repositories.recordPayment(
              '${action['invoiceId']}',
              amountMinor: (action['amountMinor'] as num).toInt(),
              method: '${action['method'] ?? 'cash'}',
              idempotencyKey: '${action['idempotencyKey']}',
            );
        }
        online.value = true;
      } on ApiException catch (e) {
        // Already-applied check-in (409) counts as done.
        if (!(action['kind'] == 'check-in' && e.statusCode == 409)) {
          remaining.add(action);
        }
        if (e.isNetwork) online.value = false;
      }
    }
    await _savePending(remaining);
    if (remaining.length != actions.length) await loadAll();
  }
}
