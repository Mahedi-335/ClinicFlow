import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import 'shell_controller.dart';

class RoleShell extends GetView<ShellController> {
  const RoleShell({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final destinations = controller.destinations;
      final index = controller.tabIndex.value.clamp(0, destinations.length - 1);
      return Scaffold(
        body: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _Header(role: controller.role.value)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                sliver: SliverToBoxAdapter(
                  child: _RoleSwitcher(
                    selected: controller.role.value,
                    onSelect: controller.selectRole,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                sliver: SliverToBoxAdapter(
                  child: _TodayOverview(
                    role: controller.role.value,
                    section: destinations[index].label,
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
            for (final d in destinations)
              NavigationDestination(
                icon: Icon(d.icon),
                selectedIcon: Icon(d.selectedIcon),
                label: d.label,
              ),
          ],
        ),
      );
    });
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.role});
  final ClinicRole role;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ClinicColors.navy, ClinicColors.navySoft, ClinicColors.teal],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.local_hospital_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              const Text(
                'ClinicFlow',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'DEV SHELL',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            role.label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            role.focus,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _RoleSwitcher extends StatelessWidget {
  const _RoleSwitcher({required this.selected, required this.onSelect});
  final ClinicRole selected;
  final ValueChanged<ClinicRole> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final role in ClinicRole.values)
          ChoiceChip(
            label: Text(role.label),
            selected: role == selected,
            onSelected: (_) => onSelect(role),
            selectedColor: ClinicColors.tealSoft,
            labelStyle: TextStyle(
              fontWeight: role == selected ? FontWeight.w700 : FontWeight.w500,
              color: ClinicColors.navy,
            ),
          ),
      ],
    );
  }
}

class _TodayOverview extends StatelessWidget {
  const _TodayOverview({required this.role, required this.section});
  final ClinicRole role;
  final String section;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          section == 'Home' ? 'Today at the clinic' : section,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: ClinicColors.navy,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Shell preview with demo counts only. Real data arrives with the API phases; no patient data is shown.',
          style: TextStyle(color: ClinicColors.slate, height: 1.35),
        ),
        const SizedBox(height: 16),
        const Row(
          children: [
            Expanded(child: _MetricCard(label: 'Appointments', value: '24', icon: Icons.calendar_month_rounded)),
            SizedBox(width: 12),
            Expanded(child: _MetricCard(label: 'Waiting', value: '6', icon: Icons.hourglass_top_rounded)),
          ],
        ),
        const SizedBox(height: 12),
        const Row(
          children: [
            Expanded(child: _MetricCard(label: 'In consultation', value: '3', icon: Icons.medical_services_rounded)),
            SizedBox(width: 12),
            Expanded(child: _MetricCard(label: 'Completed', value: '15', icon: Icons.task_alt_rounded)),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: ClinicColors.amberSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.confirmation_number_rounded, color: ClinicColors.amber),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Next token A-017',
                        style: TextStyle(fontWeight: FontWeight.w800, color: ClinicColors.navy),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Queue preview only. Live queue sync is a later phase.',
                        style: TextStyle(color: ClinicColors.slate, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const Chip(label: Text('Waiting')),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: ClinicColors.teal),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: ClinicColors.navy,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: ClinicColors.slate, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
