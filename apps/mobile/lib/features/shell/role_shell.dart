import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/widgets/widgets.dart';
import '../appointments/appointments_screen.dart';
import '../billing/billing_screen.dart';
import '../consultation/doctor_workspace.dart';
import '../dashboard/dashboard_screen.dart';
import '../diagnostics/diagnostics_screen.dart';
import '../more/more_screens.dart';
import '../patients/patients_screens.dart';
import '../queue/queue_screen.dart';
import 'shell_controller.dart';

class RoleShell extends GetView<ShellController> {
  const RoleShell({super.key});

  Widget _screenFor(ShellTab tab) => switch (tab) {
        ShellTab.home => const DashboardScreen(),
        ShellTab.patients => const PatientsScreen(),
        ShellTab.appointments => const AppointmentsScreen(),
        ShellTab.queue => const QueueScreen(),
        ShellTab.consult => const DoctorWorkspaceScreen(),
        ShellTab.diagnostics => const DiagnosticsScreen(),
        ShellTab.billing => const BillingScreen(),
        ShellTab.reports => const ReportsScreen(),
        ShellTab.more => const MoreScreen(),
      };

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final destinations = controller.destinations;
      final index = controller.tabIndex.value.clamp(0, destinations.length - 1);
      final role = controller.role.value;
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.only(bottom: Space.xxl),
            children: [
              GradientHeader(
                title: 'ClinicFlow',
                subtitle: '${role.label} · ${role.focus}',
                trailing: const DemoBadge(),
                child: Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final candidate in ClinicRole.values)
                      Semantics(
                        button: true,
                        selected: candidate == role,
                        label: 'View as ${candidate.label}',
                        child: Material(
                          color: candidate == role
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(Radii.pill),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(Radii.pill),
                            onTap: () => controller.selectRole(candidate),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(Radii.pill),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                candidate.label,
                                style: TextStyle(
                                  color: candidate == role
                                      ? ClinicColors.navy
                                      : Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.xl,
                  Space.page,
                  0,
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(
                    key: ValueKey('${role.name}-${destinations[index].tab}'),
                    child: _screenFor(destinations[index].tab),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: controller.selectTab,
          destinations: [
            for (final destination in destinations)
              NavigationDestination(
                icon: Icon(destination.icon),
                selectedIcon: Icon(destination.selectedIcon),
                label: destination.label,
                tooltip: destination.label,
              ),
          ],
        ),
      );
    });
  }
}
