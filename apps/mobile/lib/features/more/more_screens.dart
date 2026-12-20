import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/widgets/widgets.dart';
import '../appointments/appointments_screen.dart';
import '../billing/billing_screen.dart';
import '../consultation/doctor_workspace.dart';
import '../diagnostics/diagnostics_screen.dart';
import '../queue/queue_screen.dart';
import '../shell/shell_controller.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ShellController>();
    final role = shell.role.value;
    final items = <(IconData, String, String, VoidCallback)>[
      if (role.canBook)
        (
          Icons.calendar_month_rounded,
          'appointments'.tr,
          'Calendar, booking, check-in',
          () => Get.to<void>(() => const _PushedAppointments()),
        ),
      if (role.canQueueManage)
        (
          Icons.tv_rounded,
          'Waiting-room display',
          'Privacy-safe token display',
          () => Get.to<void>(() => const WaitingDisplayScreen()),
        ),
      if (role.canPrescribe)
        (
          Icons.medication_rounded,
          'Prescription builder',
          'Preview, sign, print/share',
          () => Get.to<void>(() => const PrescriptionBuilderScreen()),
        ),
      if (role.canDiagnostics)
        (
          Icons.biotech_rounded,
          'diagnostics'.tr,
          'Orders, specimen, results',
          () => Get.to<void>(() => const _PushedDiagnostics()),
        ),
      if (role.canBilling)
        (
          Icons.receipt_long_rounded,
          'billing'.tr,
          'Invoices, payments, refunds',
          () => Get.to<void>(() => const _PushedBilling()),
        ),
      if (role.canReports)
        (
          Icons.bar_chart_rounded,
          'reports'.tr,
          'Revenue, queue, workload',
          () => Get.to<void>(() => const ReportsScreen()),
        ),
      if (role.canStaff)
        (
          Icons.groups_rounded,
          'Staff & roles',
          'Invitations, suspension, access',
          () => Get.to<void>(() => const StaffScreen()),
        ),
      if (role.canStaff)
        (
          Icons.apartment_rounded,
          'Departments & rooms',
          'Facility structure',
          () => Get.to<void>(() => const DepartmentsRoomsScreen()),
        ),
      (
        Icons.settings_rounded,
        'settings'.tr,
        'Language, profile, demo role',
        () => Get.to<void>(() => const SettingsScreen()),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'more'.tr,
          subtitle: 'Only sections your role may use',
        ),
        const SizedBox(height: Space.lg),
        PremiumCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                ListTile(
                  minTileHeight: 64,
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ClinicColors.tealSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(items[i].$1, color: ClinicColors.tealDark),
                  ),
                  title: Text(
                    items[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    items[i].$3,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: ClinicColors.slate,
                  ),
                  onTap: items[i].$4,
                ),
                if (i < items.length - 1) const Divider(indent: 72),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PushedAppointments extends StatelessWidget {
  const _PushedAppointments();

  @override
  Widget build(BuildContext context) {
    return const ClinicPage(
      title: 'Appointments',
      subtitle: 'Demo schedule',
      children: [AppointmentsScreen()],
    );
  }
}

class _PushedDiagnostics extends StatelessWidget {
  const _PushedDiagnostics();

  @override
  Widget build(BuildContext context) {
    return const ClinicPage(
      title: 'Diagnostics',
      subtitle: 'Demo orders',
      children: [DiagnosticsScreen()],
    );
  }
}

class _PushedBilling extends StatelessWidget {
  const _PushedBilling();

  @override
  Widget build(BuildContext context) {
    return const ClinicPage(
      title: 'Billing',
      subtitle: 'Demo invoices',
      children: [BillingScreen()],
    );
  }
}

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    return ClinicPage(
      title: 'reports'.tr,
      subtitle: 'Demo aggregates · export jobs in live app',
      children: [
        if (!role.canReports)
          StateView.permission()
        else ...[
          Row(
            children: [
              Expanded(
                child: MetricCard(
                  label: 'revenue_today'.tr,
                  value: formatMoney(1845000),
                  icon: Icons.payments_rounded,
                  accent: ClinicColors.green,
                  soft: ClinicColors.greenSoft,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: MetricCard(
                  label: 'outstanding'.tr,
                  value: formatMoney(326000),
                  icon: Icons.account_balance_wallet_rounded,
                  accent: ClinicColors.red,
                  soft: ClinicColors.redSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              const Expanded(
                child: MetricCard(
                  label: 'No-show rate',
                  value: '8%',
                  icon: Icons.person_off_rounded,
                  accent: ClinicColors.amber,
                  soft: ClinicColors.amberSoft,
                ),
              ),
              const SizedBox(width: Space.md),
              const Expanded(
                child: MetricCard(
                  label: 'Avg. wait',
                  value: '14 min',
                  icon: Icons.timer_rounded,
                  accent: ClinicColors.blue,
                  soft: ClinicColors.blueSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xl),
          const SectionHeader(
            title: 'Appointments this week',
            subtitle: 'Completed visits per day',
          ),
          const SizedBox(height: Space.md),
          PremiumCard(
            child: SizedBox(
              height: 190,
              child: CustomPaint(
                painter: _BarChartPainter(
                  values: const [18, 24, 21, 27, 24, 12, 9],
                  labels: const [
                    'Sat',
                    'Sun',
                    'Mon',
                    'Tue',
                    'Wed',
                    'Thu',
                    'Fri',
                  ],
                ),
                size: Size.infinite,
              ),
            ),
          ),
          const SizedBox(height: Space.xl),
          const SectionHeader(title: 'Queue by status'),
          const SizedBox(height: Space.md),
          PremiumCard(
            child: Row(
              children: [
                SizedBox(
                  width: 130,
                  height: 130,
                  child: CustomPaint(
                    painter: _DonutPainter(
                      values: const [15, 6, 3],
                      colors: const [
                        ClinicColors.green,
                        ClinicColors.blue,
                        ClinicColors.amber,
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: Space.lg),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _LegendRow(
                        color: ClinicColors.green,
                        label: 'Completed · 15',
                      ),
                      _LegendRow(
                        color: ClinicColors.blue,
                        label: 'Waiting · 6',
                      ),
                      _LegendRow(
                        color: ClinicColors.amber,
                        label: 'In consultation · 3',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
          OutlinedButton.icon(
            onPressed: () =>
                showClinicSnack('Report export job is wired in Phase 9.'),
            icon: const Icon(Icons.download_rounded),
            label: const Text('Export report'),
          ),
        ],
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  _BarChartPainter({required this.values, required this.labels});

  final List<double> values;
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = values.reduce(math.max);
    final chartHeight = size.height - 34;
    final slot = size.width / values.length;
    final barWidth = math.min(34.0, slot * 0.55);
    final gridPaint = Paint()
      ..color = ClinicColors.cardBorder
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = chartHeight * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (var i = 0; i < values.length; i++) {
      final height = chartHeight * (values[i] / maxValue) * 0.92;
      final x = slot * i + (slot - barWidth) / 2;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, chartHeight - height, barWidth, height),
        topLeft: const Radius.circular(9),
        topRight: const Radius.circular(9),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [ClinicColors.teal, ClinicColors.navySoft],
          ).createShader(rect.outerRect),
      );
      final valuePainter = TextPainter(
        text: TextSpan(
          text: values[i].toInt().toString(),
          style: const TextStyle(
            color: ClinicColors.ink,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      valuePainter.paint(
        canvas,
        Offset(
          slot * i + (slot - valuePainter.width) / 2,
          chartHeight - height - 18,
        ),
      );
      final labelPainter = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: const TextStyle(color: ClinicColors.slate, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      labelPainter.paint(
        canvas,
        Offset(slot * i + (slot - labelPainter.width) / 2, chartHeight + 8),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) =>
      oldDelegate.values != values;
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.values, required this.colors});

  final List<double> values;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (sum, v) => sum + v);
    final rect = Offset.zero & size;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = (values[i] / total) * math.pi * 2;
      canvas.drawArc(
        rect.deflate(14),
        start,
        sweep * 0.96,
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22
          ..strokeCap = StrokeCap.round,
      );
      start += sweep;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: total.toInt().toString(),
        style: const TextStyle(
          color: ClinicColors.ink,
          fontSize: 26,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        (size.width - painter.width) / 2,
        (size.height - painter.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.values != values;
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
    return ClinicPage(
      title: 'Staff & roles',
      subtitle: 'Access is permission-checked on the server',
      children: [
        PremiumCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _staff.length; i++) ...[
                ListTile(
                  minTileHeight: 68,
                  leading: AvatarBadge(initials: _staff[i].$3, size: 46),
                  title: Text(
                    _staff[i].$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(_staff[i].$2),
                  trailing: const StatusChip(
                    label: 'Active',
                    icon: Icons.check_circle_rounded,
                    color: ClinicColors.green,
                    soft: ClinicColors.greenSoft,
                  ),
                ),
                if (i < _staff.length - 1) const Divider(indent: 72),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        PrimaryButton(
          label: 'Invite staff member',
          icon: Icons.person_add_rounded,
          onPressed: () => showClinicSnack(
            'Invitations send through the live API in Phase 9.',
          ),
        ),
      ],
    );
  }
}

class DepartmentsRoomsScreen extends StatelessWidget {
  const DepartmentsRoomsScreen({super.key});

  static const _departments = [
    ('Medicine', 'Room 3 · Room 4', Icons.medical_services_rounded),
    ('Paediatrics', 'Room 5', Icons.child_care_rounded),
    ('Diagnostics', 'Lab 1 · Sample collection', Icons.biotech_rounded),
    ('Reception', 'Front desk · Waiting area', Icons.support_agent_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'Departments & rooms',
      subtitle: 'Main chamber structure',
      children: [
        for (final department in _departments) ...[
          PremiumCard(
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: ClinicColors.tealSoft,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(department.$3, color: ClinicColors.tealDark),
                ),
                const SizedBox(width: Space.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        department.$1,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        department.$2,
                        style: Theme.of(context).textTheme.bodySmall,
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
          const SizedBox(height: Space.md),
        ],
        OutlinedButton.icon(
          onPressed: () =>
              showClinicSnack('Department editing connects in Phase 9.'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add department or room'),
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
      subtitle: 'Profile, language and demo controls',
      children: [
        PremiumCard(
          child: Row(
            children: [
              const AvatarBadge(initials: 'FR', size: 54),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Obx(
                  () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Demo user',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${shell.role.value.label} · Demo Care Clinic',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Language / ভাষা'),
        const SizedBox(height: Space.md),
        Obx(
          () => Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Text('English'),
                  selected: !shell.isBangla,
                  onSelected: (_) {
                    if (shell.isBangla) shell.toggleLanguage();
                  },
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: ChoiceChip(
                  label: const Text('বাংলা'),
                  selected: shell.isBangla,
                  onSelected: (_) {
                    if (!shell.isBangla) shell.toggleLanguage();
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(
          title: 'Demo role switcher',
          subtitle: 'Judge each role UI here. Live app role comes from login.',
        ),
        const SizedBox(height: Space.md),
        Obx(
          () => Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final role in ClinicRole.values)
                ChoiceChip(
                  label: Text(role.label),
                  selected: shell.role.value == role,
                  onSelected: (_) {
                    shell.selectRole(role);
                    showClinicSnack('Now viewing as ${role.label} (demo).');
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        const OfflineBanner(),
        const SizedBox(height: Space.lg),
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'About this build',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'Phase 8 premium UI with demo data. Phase 9 connects the '
                'live API, secure token storage, WebSocket queue and push '
                'notifications.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
