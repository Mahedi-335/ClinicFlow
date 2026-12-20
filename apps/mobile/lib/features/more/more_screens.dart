import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/api_repositories.dart'
    show AppNotification, dateTimeLabel;
import '../../core/repositories/repositories.dart' show DemoClinicData;
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../appointments/appointments_screen.dart';
import '../auth/auth_screens.dart' show exitDemoApp, signOutApp;
import '../billing/billing_screen.dart';
import '../consultation/doctor_workspace.dart';
import '../diagnostics/diagnostics_screen.dart';
import '../queue/queue_screen.dart';
import '../shell/shell_controller.dart';
import 'reports_screen.dart';

export 'reports_screen.dart';

typedef _MoreItem = ({
  IconData icon,
  String title,
  String subtitle,
  Color accent,
  Color soft,
  VoidCallback onTap,
});

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ShellController>();
    final role = shell.role.value;
    final clinical = <_MoreItem>[
      if (shell.can('appointments.manage') && role.canBook)
        (
          icon: Icons.calendar_month_rounded,
          title: 'appointments'.tr,
          subtitle: 'Calendar, booking, check-in',
          accent: ClinicColors.blue,
          soft: ClinicColors.blueSoft,
          onTap: () => Get.to<void>(() => const _PushedAppointments()),
        ),
      if (role.canQueueManage)
        (
          icon: Icons.tv_rounded,
          title: 'waiting_display'.tr,
          subtitle: 'Privacy-safe token display',
          accent: ClinicColors.tealDark,
          soft: ClinicColors.tealSoft,
          onTap: () => Get.to<void>(() => const WaitingDisplayScreen()),
        ),
      if (role.canPrescribe)
        (
          icon: Icons.medication_rounded,
          title: 'prescription_builder'.tr,
          subtitle: 'Preview, sign, print/share',
          accent: ClinicColors.violet,
          soft: ClinicColors.violetSoft,
          onTap: () => Get.to<void>(() => const PrescriptionBuilderScreen()),
        ),
      if (role.canDiagnostics)
        (
          icon: Icons.biotech_rounded,
          title: 'diagnostics'.tr,
          subtitle: 'Orders, specimen, results',
          accent: ClinicColors.violet,
          soft: ClinicColors.violetSoft,
          onTap: () => Get.to<void>(() => const _PushedDiagnostics()),
        ),
    ];
    final operations = <_MoreItem>[
      if (role.canBilling)
        (
          icon: Icons.receipt_long_rounded,
          title: 'billing'.tr,
          subtitle: 'Invoices, payments, refunds',
          accent: ClinicColors.green,
          soft: ClinicColors.greenSoft,
          onTap: () => Get.to<void>(() => const _PushedBilling()),
        ),
      if (role.canReports)
        (
          icon: Icons.bar_chart_rounded,
          title: 'reports'.tr,
          subtitle: 'Revenue, queue, workload',
          accent: ClinicColors.amber,
          soft: ClinicColors.amberSoft,
          onTap: () => Get.to<void>(() => const ReportsScreen()),
        ),
      if (role.canStaff)
        (
          icon: Icons.groups_rounded,
          title: 'staff_roles'.tr,
          subtitle: 'Invitations, suspension, access',
          accent: ClinicColors.blue,
          soft: ClinicColors.blueSoft,
          onTap: () => Get.to<void>(() => const StaffScreen()),
        ),
      if (role.canStaff)
        (
          icon: Icons.apartment_rounded,
          title: 'departments_rooms'.tr,
          subtitle: 'Facility structure',
          accent: ClinicColors.tealDark,
          soft: ClinicColors.tealSoft,
          onTap: () => Get.to<void>(() => const DepartmentsRoomsScreen()),
        ),
    ];
    final account = <_MoreItem>[
      (
        icon: Icons.notifications_rounded,
        title: 'notifications'.tr,
        subtitle: 'Queue, reminders and results centre',
        accent: ClinicColors.amber,
        soft: ClinicColors.amberSoft,
        onTap: () => Get.to<void>(() => const NotificationsScreen()),
      ),
      (
        icon: Icons.settings_rounded,
        title: 'settings'.tr,
        subtitle: shell.isLive
            ? 'Language, profile, sign out'
            : 'Language, profile, demo role, exit demo',
        accent: ClinicColors.slate,
        soft: ClinicColors.surface,
        onTap: () => Get.to<void>(() => const SettingsScreen()),
      ),
    ];
    final total = clinical.length + operations.length + account.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(
          title: 'more'.tr,
          subtitle: 'Only sections your role may use',
        ),
        const SizedBox(height: Space.lg),
        _ProfileHero(
          title: role.label,
          subtitle: role.focus,
          initials: role.label.substring(0, 1),
          isLive: shell.isLive,
          sectionCount: total,
        ),
        if (clinical.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          _GroupHeader(icon: Icons.medical_services_rounded, title: 'Clinical'),
          const SizedBox(height: Space.md),
          _MenuGroup(items: clinical),
        ],
        if (operations.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          _GroupHeader(icon: Icons.hub_rounded, title: 'Operations'),
          const SizedBox(height: Space.md),
          _MenuGroup(items: operations),
        ],
        const SizedBox(height: Space.xl),
        _GroupHeader(icon: Icons.person_rounded, title: 'Account'),
        const SizedBox(height: Space.md),
        _MenuGroup(items: account),
      ],
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({
    required this.title,
    required this.subtitle,
    required this.initials,
    required this.isLive,
    required this.sectionCount,
  });

  final String title;
  final String subtitle;
  final String initials;
  final bool isLive;
  final int sectionCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: ClinicColors.cardBorder),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.08),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: ClinicColors.mint.withValues(alpha: 0.55),
                            width: 1.6,
                          ),
                        ),
                        child: AvatarBadge(initials: initials, size: 58),
                      ),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: ClinicColors.ink,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ClinicColors.slate,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      if (sectionCount > 0)
                        _GlassPill(
                          icon: Icons.grid_view_rounded,
                          label: '$sectionCount sections for your role',
                        ),
                      _GlassPill(
                        icon: isLive
                            ? Icons.cloud_done_rounded
                            : Icons.science_rounded,
                        label: isLive ? 'Live clinic' : 'Demo data',
                        amber: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({
    required this.icon,
    required this.label,
    this.amber = false,
  });

  final IconData icon;
  final String label;
  final bool amber;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: ClinicColors.tealSoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: ClinicColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: amber ? ClinicColors.amber : ClinicColors.tealDark,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ClinicColors.ink,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: ClinicColors.tealDark),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
              color: ClinicColors.slate,
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.items});

  final List<_MoreItem> items;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            ListTile(
              minTileHeight: 68,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: Space.lg,
                vertical: Space.xs,
              ),
              leading: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      items[i].soft,
                      items[i].soft.withValues(alpha: 0.55),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: items[i].accent.withValues(alpha: 0.22),
                  ),
                ),
                child: Icon(items[i].icon, color: items[i].accent, size: 23),
              ),
              title: Text(
                items[i].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                ),
              ),
              subtitle: Text(
                items[i].subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: ClinicColors.surface.withValues(alpha: 0.7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: ClinicColors.slate,
                ),
              ),
              onTap: items[i].onTap,
            ),
            if (i < items.length - 1) const Divider(indent: 76),
          ],
        ],
      ),
    );
  }
}

class _PushedAppointments extends StatelessWidget {
  const _PushedAppointments();

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'appointments'.tr,
      subtitle: 'Calendar, booking, check-in',
      children: const [AppointmentsScreen()],
    );
  }
}

class _PushedDiagnostics extends StatelessWidget {
  const _PushedDiagnostics();

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'diagnostics'.tr,
      subtitle: 'Orders, specimen, results',
      children: const [DiagnosticsScreen()],
    );
  }
}

class _PushedBilling extends StatelessWidget {
  const _PushedBilling();

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'billing'.tr,
      subtitle: 'Invoices, payments, refunds',
      children: const [BillingScreen()],
    );
  }
}

class StaffScreen extends StatelessWidget {
  const StaffScreen({super.key});

  static const _staff = [
    ('Dr. Farhana Rahman', 'Doctor · Medicine', 'FR'),
    ('Arif Hossain', 'Receptionist · Main chamber', 'AH'),
    ('Sharmin Akter', 'Nurse · Main chamber', 'SA'),
    ('Rina Das', 'Diagnostic Technician · Lab', 'RD'),
    ('Imran Sheikh', 'Billing Officer', 'IS'),
  ];

  @override
  Widget build(BuildContext context) {
    final data = Get.find<ClinicData>();
    if (data.isLive) return const _LiveStaffScreen();
    return ClinicPage(
      title: 'staff_roles'.tr,
      subtitle: 'Access is permission-checked on the server',
      children: [
        _SummaryStrip(
          icon: Icons.groups_rounded,
          value: '${_staff.length}',
          label: 'team members · all active',
        ),
        const SizedBox(height: Space.lg),
        PremiumCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _staff.length; i++) ...[
                ListTile(
                  minTileHeight: 70,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: Space.lg,
                    vertical: Space.xs,
                  ),
                  leading: AvatarBadge(initials: _staff[i].$3, size: 48),
                  title: Text(
                    _staff[i].$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: ClinicColors.ink,
                    ),
                  ),
                  subtitle: Text(
                    _staff[i].$2,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: StatusChip(
                    label: 'active'.tr,
                    icon: Icons.check_circle_rounded,
                    color: ClinicColors.green,
                    soft: ClinicColors.greenSoft,
                  ),
                ),
                if (i < _staff.length - 1) const Divider(indent: 78),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        PrimaryButton(
          label: 'invite_staff'.tr,
          icon: Icons.person_add_rounded,
          onPressed: () =>
              showClinicSnack('Invitations send through the live API.'),
        ),
      ],
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        gradient: heroGradient,
        borderRadius: BorderRadius.circular(Radii.card),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.24),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: Stack(
          children: [
            const Positioned.fill(child: PulseMotif(opacity: 0.6)),
            Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Icon(icon, color: ClinicColors.mint, size: 26),
                ),
                const SizedBox(width: Space.lg),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    height: 1,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.86),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DepartmentsRoomsScreen extends StatelessWidget {
  const DepartmentsRoomsScreen({super.key});

  static const _departments = [
    (
      'Medicine',
      'Room 3 · Room 4',
      Icons.medical_services_rounded,
      ClinicColors.tealDark,
      ClinicColors.tealSoft,
    ),
    (
      'Paediatrics',
      'Room 5',
      Icons.child_care_rounded,
      ClinicColors.violet,
      ClinicColors.violetSoft,
    ),
    (
      'Diagnostics',
      'Lab 1 · Sample collection',
      Icons.biotech_rounded,
      ClinicColors.blue,
      ClinicColors.blueSoft,
    ),
    (
      'Reception',
      'Front desk · Waiting area',
      Icons.support_agent_rounded,
      ClinicColors.amber,
      ClinicColors.amberSoft,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final data = Get.find<ClinicData>();
    if (data.isLive) return const _LiveDepartmentsScreen();
    return ClinicPage(
      title: 'departments_rooms'.tr,
      subtitle: 'Main chamber structure',
      children: [
        _SummaryStrip(
          icon: Icons.apartment_rounded,
          value: '${_departments.length}',
          label: 'departments · main chamber',
        ),
        const SizedBox(height: Space.lg),
        for (var i = 0; i < _departments.length; i++) ...[
          AnimatedEntrance(
            delay: Duration(milliseconds: 50 * i),
            child: PremiumCard(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          _departments[i].$5,
                          _departments[i].$5.withValues(alpha: 0.55),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: _departments[i].$4.withValues(alpha: 0.22),
                      ),
                    ),
                    child: Icon(
                      _departments[i].$3,
                      color: _departments[i].$4,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _departments[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: ClinicColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: Space.xs,
                          runSpacing: Space.xs,
                          children: [
                            for (final room in _departments[i].$2.split(' · '))
                              StatusChip(
                                label: room,
                                icon: Icons.meeting_room_rounded,
                                color: _departments[i].$4,
                                soft: _departments[i].$5,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: ClinicColors.slate,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        OutlinedButton.icon(
          onPressed: () =>
              showClinicSnack('Add departments from facility setup.'),
          icon: const Icon(Icons.add_rounded),
          label: const Text(
            'Add department or room',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ShellController>();
    return ClinicPage(
      title: 'settings'.tr,
      subtitle: shell.isLive
          ? 'Profile, language and session'
          : 'Profile, language and demo controls',
      children: [
        Obx(
          () => _ProfileHero(
            title: shell.isLive
                ? (shell.session?.user?.displayName ?? 'User')
                : 'Demo user',
            subtitle: shell.isLive
                ? '${shell.role.value.label} · ${shell.session?.user?.email ?? ''}'
                : '${shell.role.value.label} · Demo Care Clinic',
            initials: shell.isLive && shell.session?.user != null
                ? shell.session!.user!.displayName
                    .split(' ')
                    .map((e) => e.isEmpty ? '' : e[0])
                    .take(2)
                    .join()
                    .toUpperCase()
                : 'FR',
            isLive: shell.isLive,
            sectionCount: 0,
          ),
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(title: 'language_bangla'.tr),
        const SizedBox(height: Space.md),
        Obx(
          () => _LanguageToggle(
            isBangla: shell.isBangla,
            onEnglish: () {
              if (shell.isBangla) shell.toggleLanguage();
            },
            onBangla: () {
              if (!shell.isBangla) shell.toggleLanguage();
            },
          ),
        ),
        if (!shell.isLive) ...[
          const SizedBox(height: Space.xl),
          SectionHeader(
            title: 'demo_role'.tr,
            subtitle:
                'Judge each role UI here. Live app role comes from login.',
          ),
          const SizedBox(height: Space.md),
          Obx(
            () => Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final role in ClinicRole.values)
                  _RoleChip(
                    label: role.label,
                    selected: shell.role.value == role,
                    onTap: () {
                      shell.selectRole(role);
                      showClinicSnack('Now viewing as ${role.label} (demo).');
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
          // The one exit-demo place in the app.
          OutlinedButton.icon(
            onPressed: exitDemoApp,
            icon: const Icon(Icons.logout_rounded),
            label: Text(
              'exit_demo'.tr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        const OfflineBanner(),
        const SizedBox(height: Space.lg),
        PremiumCard(
          padding: const EdgeInsets.all(Space.xl),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: heroGradient,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.info_rounded,
                  color: ClinicColors.mint,
                  size: 23,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'about_build'.tr,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      shell.isLive
                          ? 'Live API connected. Tokens are stored securely on '
                              'this device; queue updates sync over WebSocket.'
                          : 'Demo mode with labelled demo data. Live mode '
                              'connects the real clinic API.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (shell.isLive) ...[
          const SizedBox(height: Space.lg),
          // The one sign-out place in the app (same slot as Exit demo).
          OutlinedButton.icon(
            onPressed: signOutApp,
            icon: const Icon(Icons.logout_rounded),
            label: Text(
              'sign_out'.tr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}

/// Segmented English / বাংলা toggle: equal halves, selected is aurora.
class _LanguageToggle extends StatelessWidget {
  const _LanguageToggle({
    required this.isBangla,
    required this.onEnglish,
    required this.onBangla,
  });

  final bool isBangla;
  final VoidCallback onEnglish;
  final VoidCallback onBangla;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: ClinicColors.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(Radii.inner + 4),
        border: Border.all(color: ClinicColors.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _LanguageSegment(
              label: 'English',
              sublabel: 'EN',
              selected: !isBangla,
              onTap: onEnglish,
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: _LanguageSegment(
              label: 'বাংলা',
              sublabel: 'BN',
              selected: isBangla,
              onTap: onBangla,
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageSegment extends StatelessWidget {
  const _LanguageSegment({
    required this.label,
    required this.sublabel,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String sublabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.inner),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.sm,
            ),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              borderRadius: BorderRadius.circular(Radii.inner),
              boxShadow: selected ? softShadow(0.18) : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selected) ...[
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: ClinicColors.mint,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: selected ? Colors.white : ClinicColors.ink,
                          height: 1.2,
                        ),
                      ),
                      Text(
                        sublabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          color: selected
                              ? Colors.white.withValues(alpha: 0.75)
                              : ClinicColors.slate,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.pill),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: Space.md,
            ),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              color: selected ? null : Colors.white,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(
                color: selected ? Colors.transparent : ClinicColors.cardBorder,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: ClinicColors.mint,
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: selected ? Colors.white : ClinicColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Notification centre: one simple list. Unread items carry a dot
/// and bold title; tapping an item (or "Mark read") marks it read,
/// and failed/suppressed items can be re-queued with Retry when the
/// role may do that (backend: exports.manage / organization.manage).
/// Demo mode uses clearly labelled local demo notifications and the
/// same actions mutate only the demo list on this device.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _busy = <String>{};
  List<AppNotification> _demoItems = const [];

  ClinicData get _data => Get.find<ClinicData>();
  bool get _isLive => _data.isLive;

  @override
  void initState() {
    super.initState();
    if (_isLive) {
      // Fresh list each time the centre opens; errors land in
      // ClinicData.notificationsError for the error state below.
      _data.refreshNotifications();
    } else {
      _demoItems = DemoClinicData.instance.demoNotifications();
    }
  }

  bool get _canRetry =>
      !_isLive ||
      _data.session.canAny(['exports.manage', 'organization.manage']);

  Future<void> _markRead(AppNotification item) async {
    if (!item.isUnread || _busy.contains(item.id)) return;
    if (!_isLive) {
      DemoClinicData.instance.markDemoNotificationRead(item.id);
      setState(
        () => _demoItems = DemoClinicData.instance.demoNotifications(),
      );
      return;
    }
    setState(() => _busy.add(item.id));
    try {
      await _data.markNotificationRead(item.id);
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  Future<void> _retry(AppNotification item) async {
    if (!item.canRetry || _busy.contains(item.id)) return;
    if (!_isLive) {
      DemoClinicData.instance.retryDemoNotification(item.id);
      setState(
        () => _demoItems = DemoClinicData.instance.demoNotifications(),
      );
      showClinicSnack('notification_retry_queued'.tr);
      return;
    }
    setState(() => _busy.add(item.id));
    try {
      await _data.retryNotification(item.id);
      showClinicSnack('notification_retry_queued'.tr);
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'notifications'.tr,
      subtitle: _isLive ? 'notifications_sub'.tr : 'demo_notifications_sub'.tr,
      children: [
        if (!_isLive) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: StatusChip(
              label: 'demo_data'.tr,
              icon: Icons.science_rounded,
              color: ClinicColors.amber,
              soft: ClinicColors.amberSoft,
            ),
          ),
          const SizedBox(height: Space.md),
          _list(_demoItems),
        ] else
          Obx(() {
            final items = _data.notifications.toList();
            final error = _data.notificationsError.value;
            if (items.isEmpty && _data.notificationsLoading.value) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: Space.xxl),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (items.isEmpty && error != null) {
              return StateView(
                icon: Icons.cloud_off_rounded,
                title: 'could_not_load_notifications'.tr,
                message: error,
                actionLabel: 'retry'.tr,
                onAction: _data.refreshNotifications,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ...[
                  Row(
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        size: 18,
                        color: ClinicColors.red,
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          'could_not_load_notifications'.tr,
                          style: const TextStyle(
                            color: ClinicColors.red,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _data.refreshNotifications,
                        child: Text('retry'.tr),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                ],
                _list(items),
              ],
            );
          }),
      ],
    );
  }

  Widget _list(List<AppNotification> items) {
    if (items.isEmpty) {
      return StateView(
        icon: Icons.notifications_none_rounded,
        title: 'no_notifications'.tr,
        message: 'no_notifications_sub'.tr,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items) ...[
          _NotificationRow(
            item: item,
            busy: _busy.contains(item.id),
            canRetry: _canRetry,
            onTap: () => _markRead(item),
            onMarkRead: () => _markRead(item),
            onRetry: () => _retry(item),
          ),
          const SizedBox(height: Space.md),
        ],
      ],
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.item,
    required this.busy,
    required this.canRetry,
    required this.onTap,
    required this.onMarkRead,
    required this.onRetry,
  });

  final AppNotification item;
  final bool busy;
  final bool canRetry;
  final VoidCallback onTap;
  final VoidCallback onMarkRead;
  final VoidCallback onRetry;

  String get _channelLabel => switch (item.channel) {
        'sms' => 'SMS',
        'email' => 'Email',
        'push' => 'Push',
        _ => 'In-app',
      };

  String get _statusLabel {
    final key = 'notif_status_${item.status}';
    final label = key.tr;
    return label == key ? item.status : label;
  }

  @override
  Widget build(BuildContext context) {
    final failed = item.status == 'failed';
    final meta = [
      _channelLabel,
      _statusLabel,
      if (item.createdAt != null) dateTimeLabel(item.createdAt),
    ].join(' · ');
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      onTap: item.isUnread && !busy ? onTap : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Unread dot; read items keep the space so rows align.
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: item.isUnread ? ClinicColors.teal : Colors.transparent,
              ),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight:
                        item.isUnread ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 15.5,
                    color: ClinicColors.ink,
                    height: 1.3,
                  ),
                ),
                if (item.body.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: Space.sm),
                Text(
                  meta,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: failed ? ClinicColors.red : ClinicColors.slate,
                  ),
                ),
                if (failed && (item.failureReason?.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.failureReason!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ClinicColors.red,
                    ),
                  ),
                ],
                if (item.isUnread || (item.canRetry && canRetry)) ...[
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.sm,
                    children: [
                      if (item.isUnread)
                        OutlinedButton.icon(
                          onPressed: busy ? null : onMarkRead,
                          icon: const Icon(Icons.done_rounded, size: 18),
                          label: Text('mark_read'.tr),
                        ),
                      if (item.canRetry && canRetry)
                        FilledButton.icon(
                          onPressed: busy ? null : onRetry,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text('retry'.tr),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (busy) ...[
            const SizedBox(width: Space.sm),
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ],
      ),
    );
  }
}

class _LiveStaffScreen extends StatefulWidget {
  const _LiveStaffScreen();
  @override
  State<_LiveStaffScreen> createState() => _LiveStaffScreenState();
}

class _LiveStaffScreenState extends State<_LiveStaffScreen> {
  List<Map<String, dynamic>> _staff = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final staff = await Get.find<ClinicData>().repositories.staff();
      if (mounted) {
        setState(() {
          _staff = staff;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _loading = false);
      showClinicSnack(e.message);
    }
  }

  Future<void> _invite() async {
    final email = TextEditingController();
    final name = TextEditingController();
    var role = 'receptionist';
    // Null = organization-wide (all facilities), the safe default
    // only when the admin does not pick a single branch.
    String? facilityId;
    final facilities = Get.find<ClinicData>().session.facilities;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Invite staff member'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Full name'),
            ),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            DropdownButtonFormField<String>(
              initialValue: role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: const [
                DropdownMenuItem(value: 'doctor', child: Text('Doctor')),
                DropdownMenuItem(
                  value: 'receptionist',
                  child: Text('Receptionist'),
                ),
                DropdownMenuItem(value: 'nurse', child: Text('Nurse')),
                DropdownMenuItem(
                  value: 'billing_officer',
                  child: Text('Billing'),
                ),
                DropdownMenuItem(
                  value: 'diagnostic_technician',
                  child: Text('Diagnostic technician'),
                ),
                DropdownMenuItem(
                  value: 'clinic_administrator',
                  child: Text('Administrator'),
                ),
              ],
              onChanged: (value) => role = value ?? role,
            ),
            if (facilities.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: facilityId,
                decoration: InputDecoration(labelText: 'invite_facility'.tr),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text('invite_all_facilities'.tr),
                  ),
                  for (final facility in facilities)
                    DropdownMenuItem<String?>(
                      value: facility.id,
                      child: Text(facility.name),
                    ),
                ],
                onChanged: (value) => facilityId = value,
              ),
              const SizedBox(height: Space.sm),
              Text(
                'invite_facility_hint'.tr,
                style: const TextStyle(
                  color: ClinicColors.slate,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send invitation'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Get.find<ClinicData>().repositories.inviteStaff(
            email: email.text.trim(),
            displayName: name.text.trim(),
            role: role,
            facilityId: facilityId,
          );
      showClinicSnack('Invitation sent to ${email.text.trim()}.');
      await _load();
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    }
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((e) => e.isEmpty);
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'staff_roles'.tr,
      subtitle: 'Access is permission-checked on the server',
      children: [
        if (_loading)
          const PremiumCard(
            padding: EdgeInsets.all(Space.xxl),
            child: Column(
              children: [
                CircularProgressIndicator(color: ClinicColors.teal),
                SizedBox(height: Space.lg),
                Text(
                  'Loading team…',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: ClinicColors.slate,
                  ),
                ),
              ],
            ),
          )
        else if (_staff.isEmpty)
          StateView.empty(title: 'No staff yet')
        else ...[
          _SummaryStrip(
            icon: Icons.groups_rounded,
            value: '${_staff.length}',
            label: 'team members',
          ),
          const SizedBox(height: Space.lg),
          PremiumCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _staff.length; i++) ...[
                  ListTile(
                    minTileHeight: 70,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: Space.lg,
                      vertical: Space.xs,
                    ),
                    leading: AvatarBadge(
                      initials: _initials(
                        '${_staff[i]['displayName'] ?? 'Staff'}',
                      ),
                      size: 48,
                    ),
                    title: Text(
                      '${_staff[i]['displayName'] ?? 'Staff'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    subtitle: Text(
                      '${_staff[i]['email'] ?? ''} · ${(_staff[i]['roles'] as List?)?.map((r) => (r as Map)['role']).join(', ') ?? ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: StatusChip(
                      label: '${_staff[i]['status'] ?? 'active'}',
                      icon: Icons.check_circle_rounded,
                      color: ClinicColors.green,
                      soft: ClinicColors.greenSoft,
                    ),
                  ),
                  if (i < _staff.length - 1) const Divider(indent: 78),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.lg),
        PrimaryButton(
          label: 'invite_staff'.tr,
          icon: Icons.person_add_rounded,
          onPressed: _invite,
        ),
      ],
    );
  }
}

class _LiveDepartmentsScreen extends StatefulWidget {
  const _LiveDepartmentsScreen();
  @override
  State<_LiveDepartmentsScreen> createState() => _LiveDepartmentsScreenState();
}

class _LiveDepartmentsScreenState extends State<_LiveDepartmentsScreen> {
  List<Map<String, dynamic>> _departments = const [];
  List<Map<String, dynamic>> _rooms = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repositories = Get.find<ClinicData>().repositories;
    try {
      final departments = await repositories.departments();
      final rooms = await repositories.rooms();
      if (mounted) {
        setState(() {
          _departments = departments;
          _rooms = rooms;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _loading = false);
      showClinicSnack(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'departments_rooms'.tr,
      subtitle: 'Live facility structure',
      children: [
        if (_loading)
          const PremiumCard(
            padding: EdgeInsets.all(Space.xxl),
            child: Column(
              children: [
                CircularProgressIndicator(color: ClinicColors.teal),
                SizedBox(height: Space.lg),
                Text(
                  'Loading facility…',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: ClinicColors.slate,
                  ),
                ),
              ],
            ),
          )
        else ...[
          _SummaryStrip(
            icon: Icons.apartment_rounded,
            value: '${_departments.length}',
            label: 'departments · ${_rooms.length} rooms',
          ),
          const SizedBox(height: Space.xl),
          const SectionHeader(title: 'Departments'),
          const SizedBox(height: Space.md),
          if (_departments.isEmpty)
            StateView.empty(title: 'No departments yet')
          else
            for (final department in _departments) ...[
              _FacilityCard(
                icon: Icons.apartment_rounded,
                accent: ClinicColors.tealDark,
                soft: ClinicColors.tealSoft,
                name: '${department['name'] ?? 'Department'}',
                code: '${department['code'] ?? ''}',
              ),
              const SizedBox(height: Space.md),
            ],
          const SizedBox(height: Space.sm),
          const SectionHeader(title: 'Rooms'),
          const SizedBox(height: Space.md),
          if (_rooms.isEmpty)
            StateView.empty(title: 'No rooms yet')
          else
            for (final room in _rooms) ...[
              _FacilityCard(
                icon: Icons.meeting_room_rounded,
                accent: ClinicColors.blue,
                soft: ClinicColors.blueSoft,
                name: '${room['name'] ?? 'Room'}',
                code: '${room['code'] ?? ''}',
              ),
              const SizedBox(height: Space.md),
            ],
        ],
      ],
    );
  }
}

class _FacilityCard extends StatelessWidget {
  const _FacilityCard({
    required this.icon,
    required this.accent,
    required this.soft,
    required this.name,
    required this.code,
  });

  final IconData icon;
  final Color accent;
  final Color soft;
  final String name;
  final String code;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [soft, soft.withValues(alpha: 0.55)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accent.withValues(alpha: 0.22)),
            ),
            child: Icon(icon, color: accent, size: 25),
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    color: ClinicColors.ink,
                  ),
                ),
                if (code.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  StatusChip(
                    label: code,
                    icon: Icons.badge_rounded,
                    color: accent,
                    soft: soft,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
