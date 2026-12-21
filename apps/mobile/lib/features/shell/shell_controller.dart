import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/api/clinicflow_api_client.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart';

/// Roles mirror backend separations: receptionist has no clinical or
/// billing access, billing has no clinical access, nurse records vitals,
/// doctor owns consultation/prescription. The demo role switcher exists
/// only so every role UI can be judged; Phase 9 takes the role from the
/// authenticated session and the switcher disappears.
enum ClinicRole {
  doctor('Doctor', 'Consultation, prescriptions, follow-up'),
  receptionist('Receptionist', 'Registration, appointments, queue'),
  nurse('Nurse', 'Clinical support, vitals, queue'),
  billing('Billing', 'Invoices, payments, refunds'),
  administrator('Administrator', 'Operations, staff, reports');

  const ClinicRole(this.label, this.focus);
  final String label;
  final String focus;

  bool get canClinical => this == ClinicRole.doctor || this == ClinicRole.nurse;
  bool get canPrescribe => this == ClinicRole.doctor;
  bool get canBilling =>
      this == ClinicRole.billing || this == ClinicRole.administrator;
  bool get canQueueManage => this != ClinicRole.billing;
  bool get canDiagnostics =>
      this == ClinicRole.doctor ||
      this == ClinicRole.nurse ||
      this == ClinicRole.administrator;
  bool get canReports =>
      this == ClinicRole.administrator || this == ClinicRole.billing;
  bool get canStaff => this == ClinicRole.administrator;
  bool get canBook => this != ClinicRole.billing;
}

enum ShellTab {
  home,
  patients,
  appointments,
  queue,
  consult,
  diagnostics,
  billing,
  reports,
  more,
}

class ShellDestination {
  const ShellDestination(this.tab, this.labelKey, this.icon, this.selectedIcon);

  final ShellTab tab;
  final String labelKey;
  final IconData icon;
  final IconData selectedIcon;

  String get label => labelKey.tr;
}

const _home = ShellDestination(
  ShellTab.home,
  'home',
  Icons.home_outlined,
  Icons.home_rounded,
);
const _patients = ShellDestination(
  ShellTab.patients,
  'patients',
  Icons.people_outline_rounded,
  Icons.people_rounded,
);
const _appointments = ShellDestination(
  ShellTab.appointments,
  'appointments',
  Icons.calendar_month_outlined,
  Icons.calendar_month_rounded,
);
const _queue = ShellDestination(
  ShellTab.queue,
  'queue',
  Icons.confirmation_number_outlined,
  Icons.confirmation_number_rounded,
);
const _consult = ShellDestination(
  ShellTab.consult,
  'consult',
  Icons.medical_services_outlined,
  Icons.medical_services_rounded,
);
const _diagnostics = ShellDestination(
  ShellTab.diagnostics,
  'diagnostics',
  Icons.biotech_outlined,
  Icons.biotech_rounded,
);
const _billing = ShellDestination(
  ShellTab.billing,
  'billing',
  Icons.receipt_long_outlined,
  Icons.receipt_long_rounded,
);
const _reports = ShellDestination(
  ShellTab.reports,
  'reports',
  Icons.bar_chart_outlined,
  Icons.bar_chart_rounded,
);
const _more = ShellDestination(
  ShellTab.more,
  'more',
  Icons.grid_view_outlined,
  Icons.grid_view_rounded,
);

class ShellController extends GetxController {
  ShellController() {
    // Screens read ClinicData for live/demo branching. In tests and
    // demo judgement flows nobody registered it, so default to an
    // explicit demo session instead of crashing.
    if (!Get.isRegistered<SessionController>()) {
      final session = SessionController(config: const ApiConfig.demo());
      Get.put(session, permanent: true);
      Get.put(ClinicData(session), permanent: true);
    }
  }

  final role = ClinicRole.doctor.obs;
  final tabIndex = 0.obs;
  final locale = const Locale('en', 'US').obs;

  SessionController? get session => Get.isRegistered<SessionController>()
      ? Get.find<SessionController>()
      : null;
  bool get isLive => session?.isLive ?? false;
  bool get isDemo => session?.isDemo ?? true;

  /// Live mode: role comes from the authenticated session.
  void applySessionRole() {
    final codes = session?.user?.roleCodes ?? const <String>{};
    role.value = clinicRoleForCodes(codes);
    tabIndex.value = 0;
  }

  bool can(String permission) => !isLive || (session?.can(permission) ?? false);
  bool canAny(List<String> permissions) =>
      !isLive || (session?.canAny(permissions) ?? false);

  List<ShellDestination> get destinations {
    if (isLive && session?.user != null) {
      final permitted = <ShellDestination>[
        _home,
        if (can('patients.read')) _patients,
        if (can('appointments.manage')) _appointments,
        if (can('queue.manage')) _queue,
        if (canAny(['encounters.create', 'encounters.read'])) _consult,
        if (canAny([
          'diagnostics.order',
          'diagnostics.result.enter',
          'diagnostics.result.authorize',
        ]))
          _diagnostics,
        if (canAny(['billing.create', 'payments.record', 'refunds.approve']))
          _billing,
        if (can('reports.read')) _reports,
      ];
      // Bottom bar stays readable: home + up to 3 work tabs + more.
      // Remaining permitted sections live under More.
      return [...permitted.take(4), _more];
    }
    return switch (role.value) {
      ClinicRole.doctor => const [_home, _patients, _queue, _consult, _more],
      ClinicRole.receptionist => const [
          _home,
          _patients,
          _appointments,
          _queue,
          _more,
        ],
      ClinicRole.nurse => const [_home, _patients, _queue, _diagnostics, _more],
      ClinicRole.billing => const [_home, _billing, _patients, _reports, _more],
      ClinicRole.administrator => const [
          _home,
          _appointments,
          _queue,
          _billing,
          _more,
        ],
    };
  }

  ShellTab get currentTab =>
      destinations[tabIndex.value.clamp(0, destinations.length - 1)].tab;

  void selectRole(ClinicRole next) {
    role.value = next;
    tabIndex.value = 0;
  }

  void selectTab(int index) => tabIndex.value = index;

  void goToTab(ShellTab tab) {
    final index = destinations.indexWhere((d) => d.tab == tab);
    if (index >= 0) tabIndex.value = index;
  }

  void toggleLanguage() {
    locale.value =
        isBangla ? const Locale('en', 'US') : const Locale('bn', 'BD');
    Get.updateLocale(locale.value);
  }

  bool get isBangla => locale.value.languageCode == 'bn';
}

/// Maps backend role codes onto the Phase 8 role UI. Permissions,
/// not this label, decide what is actually reachable in live mode.
ClinicRole clinicRoleForCodes(Set<String> codes) {
  if (codes.contains('doctor') || codes.contains('medical_director')) {
    return ClinicRole.doctor;
  }
  if (codes.contains('receptionist')) return ClinicRole.receptionist;
  if (codes.contains('nurse') ||
      codes.contains('diagnostic_technician') ||
      codes.contains('lab_reviewer')) {
    return ClinicRole.nurse;
  }
  if (codes.contains('billing_officer')) return ClinicRole.billing;
  return ClinicRole.administrator;
}
