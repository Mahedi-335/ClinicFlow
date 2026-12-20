import 'package:flutter/material.dart';
import 'package:get/get.dart';

enum ClinicRole {
  doctor('Doctor', 'Consultation, prescriptions, follow-up'),
  receptionist('Receptionist', 'Registration, appointments, queue'),
  nurse('Nurse', 'Clinical support, vitals, queue'),
  administrator('Administrator', 'Operations, staff, reports');

  const ClinicRole(this.label, this.focus);
  final String label;
  final String focus;
}

class ShellDestination {
  const ShellDestination(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Role shell state. Real role and permissions will come from the API
/// session in the auth phase; the switcher here proves the shell filters
/// navigation by role from day one.
class ShellController extends GetxController {
  final role = ClinicRole.doctor.obs;
  final tabIndex = 0.obs;

  List<ShellDestination> get destinations => switch (role.value) {
        ClinicRole.doctor => const [
            ShellDestination('Home', Icons.home_outlined, Icons.home),
            ShellDestination('Patients', Icons.people_outline, Icons.people),
            ShellDestination('Appointments', Icons.calendar_month_outlined, Icons.calendar_month),
            ShellDestination('Queue', Icons.confirmation_number_outlined, Icons.confirmation_number),
            ShellDestination('Profile', Icons.person_outline, Icons.person),
          ],
        ClinicRole.receptionist => const [
            ShellDestination('Home', Icons.home_outlined, Icons.home),
            ShellDestination('Patients', Icons.people_outline, Icons.people),
            ShellDestination('Appointments', Icons.calendar_month_outlined, Icons.calendar_month),
            ShellDestination('Queue', Icons.confirmation_number_outlined, Icons.confirmation_number),
            ShellDestination('Profile', Icons.person_outline, Icons.person),
          ],
        ClinicRole.nurse => const [
            ShellDestination('Home', Icons.home_outlined, Icons.home),
            ShellDestination('Patients', Icons.people_outline, Icons.people),
            ShellDestination('Queue', Icons.confirmation_number_outlined, Icons.confirmation_number),
            ShellDestination('Profile', Icons.person_outline, Icons.person),
          ],
        ClinicRole.administrator => const [
            ShellDestination('Home', Icons.home_outlined, Icons.home),
            ShellDestination('Appointments', Icons.calendar_month_outlined, Icons.calendar_month),
            ShellDestination('Queue', Icons.confirmation_number_outlined, Icons.confirmation_number),
            ShellDestination('Reports', Icons.bar_chart_outlined, Icons.bar_chart),
            ShellDestination('Profile', Icons.person_outline, Icons.person),
          ],
      };

  void selectRole(ClinicRole next) {
    role.value = next;
    tabIndex.value = 0;
  }

  void selectTab(int index) => tabIndex.value = index;
}
