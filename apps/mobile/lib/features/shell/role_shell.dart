import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/session/clinic_data.dart';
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
        ShellTab.reports => const ReportsScreen(embedded: true),
        ShellTab.more => const MoreScreen(),
      };

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final destinations = controller.destinations;
      final index = controller.tabIndex.value.clamp(0, destinations.length - 1);
      final role = controller.role.value;
      final session = controller.session;
      final live = controller.isLive && session?.user != null;
      final data =
          Get.isRegistered<ClinicData>() ? Get.find<ClinicData>() : null;
      final offline = live && !(data?.online.value ?? true);
      final pending = live ? (data?.pendingCount.value ?? 0) : 0;
      return Scaffold(
        backgroundColor: ClinicColors.surface,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 110),
            children: [
              // One slim demo label on every tab; exit lives only in
              // More > Settings.
              if (controller.isDemo)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.page,
                    Space.md,
                    Space.page,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.lg,
                        vertical: Space.sm,
                      ),
                      decoration: BoxDecoration(
                        color: ClinicColors.amberSoft,
                        borderRadius: BorderRadius.circular(Radii.pill),
                        border: Border.all(
                          color: ClinicColors.gold.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.science_rounded,
                            size: 16,
                            color: ClinicColors.amber,
                          ),
                          const SizedBox(width: Space.sm),
                          Flexible(
                            child: Text(
                              'demo_banner'.tr,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: ClinicColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (offline || pending > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.page,
                    Space.md,
                    Space.page,
                    0,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.lg,
                      vertical: Space.md,
                    ),
                    decoration: BoxDecoration(
                      color: ClinicColors.amberSoft,
                      borderRadius: BorderRadius.circular(Radii.inner),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.cloud_off_rounded,
                          size: 19,
                          color: ClinicColors.amber,
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: Text(
                            offline
                                ? 'Offline — showing last data'
                                : '$pending action(s) waiting to sync',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: ClinicColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.lg,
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
        bottomNavigationBar: _FloatingNav(
          destinations: destinations,
          index: index,
          onSelect: controller.selectTab,
        ),
      );
    });
  }
}

/// Floating ink-navy pill navigation with luminous active indicator —
/// designed, never the default Material bar.
class _FloatingNav extends StatelessWidget {
  const _FloatingNav({
    required this.destinations,
    required this.index,
    required this.onSelect,
  });

  final List<ShellDestination> destinations;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          gradient: heroGradient,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: [
            BoxShadow(
              color: ClinicColors.navy.withValues(alpha: 0.38),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Row(
          children: [
            for (var i = 0; i < destinations.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: destinations[i].label,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      constraints: const BoxConstraints(minHeight: 54),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        gradient: i == index ? tealGradient : null,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: i == index
                            ? [
                                BoxShadow(
                                  color: ClinicColors.mint.withValues(
                                    alpha: 0.45,
                                  ),
                                  blurRadius: 14,
                                  offset: const Offset(0, 5),
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            i == index
                                ? destinations[i].selectedIcon
                                : destinations[i].icon,
                            size: 23,
                            color: i == index
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.62),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              destinations[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: i == index
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: i == index
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.62),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
