import 'package:flutter/material.dart';
import 'package:get/get.dart';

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
  final role = ClinicRole.doctor.obs;
  final tabIndex = 0.obs;
  final locale = const Locale('en', 'US').obs;

  List<ShellDestination> get destinations => switch (role.value) {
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
    locale.value = isBangla
        ? const Locale('en', 'US')
        : const Locale('bn', 'BD');
    Get.updateLocale(locale.value);
  }

  bool get isBangla => locale.value.languageCode == 'bn';
}
