import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/clinic_data.dart';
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
      if (shell.can('appointments.manage') && role.canBook)
        (
          Icons.calendar_month_rounded,
          'appointments'.tr,
          'Calendar, booking, check-in',
          () => Get.to<void>(() => const _PushedAppointments()),
        ),
      if (role.canQueueManage)
        (
          Icons.tv_rounded,
          'waiting_display'.tr,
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
          'staff_roles'.tr,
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
        Icons.notifications_rounded,
        'notifications'.tr,
        'Queue, reminders and results centre',
        () => Get.to<void>(() => const NotificationsScreen()),
      ),
      (
        Icons.settings_rounded,
        'settings'.tr,
        shell.isLive
            ? 'Language, profile, sign out'
            : 'Language, profile, demo role',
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
        Container(
          padding: const EdgeInsets.all(Space.xl),
          decoration: BoxDecoration(
            gradient: heroGradient,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: ClinicColors.navy.withValues(alpha: 0.26),
                blurRadius: 26,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                const Positioned.fill(child: PulseMotif(opacity: 0.7)),
                Row(
                  children: [
                    AvatarBadge(
                      initials: role.label.substring(0, 1),
                      size: 56,
                    ),
                    const SizedBox(width: Space.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            role.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            role.focus,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!shell.isLive) const DemoBadge(),
                  ],
                ),
              ],
            ),
          ),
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
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [ClinicColors.tealSoft, ClinicColors.mintSoft],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: ClinicColors.teal.withValues(alpha: 0.20),
                      ),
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
      subtitle: 'Calendar, booking, check-in',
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
      subtitle: 'Orders, specimen, results',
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
      subtitle: 'Invoices, payments, refunds',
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
          EqualMetricRow(
            left: MetricCard(
              label: 'revenue_today'.tr,
              value: formatMoney(1845000),
              icon: Icons.payments_rounded,
              accent: ClinicColors.green,
              soft: ClinicColors.greenSoft,
              trend: const [0.25, 0.42, 0.38, 0.6, 0.74, 0.9],
            ),
            right: MetricCard(
              label: 'outstanding'.tr,
              value: formatMoney(326000),
              icon: Icons.account_balance_wallet_rounded,
              accent: ClinicColors.red,
              soft: ClinicColors.redSoft,
              trend: const [0.85, 0.72, 0.66, 0.52, 0.44, 0.3],
            ),
          ),
          const SizedBox(height: Space.md),
          const EqualMetricRow(
            left: MetricCard(
              label: 'No-show rate',
              value: '8%',
              icon: Icons.person_off_rounded,
              accent: ClinicColors.amber,
              soft: ClinicColors.amberSoft,
              trend: [0.6, 0.5, 0.55, 0.42, 0.36, 0.3],
            ),
            right: MetricCard(
              label: 'Avg. wait',
              value: '14 min',
              icon: Icons.timer_rounded,
              accent: ClinicColors.blue,
              soft: ClinicColors.blueSoft,
              trend: [0.7, 0.62, 0.58, 0.48, 0.4, 0.34],
            ),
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
            colors: [ClinicColors.mint, ClinicColors.tealDark],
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
    final data = Get.find<ClinicData>();
    if (data.isLive) return const _LiveStaffScreen();
    return ClinicPage(
      title: 'staff_roles'.tr,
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
          onPressed: () =>
              showClinicSnack('Invitations send through the live API.'),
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
    final data = Get.find<ClinicData>();
    if (data.isLive) return const _LiveDepartmentsScreen();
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
              showClinicSnack('Add departments from facility setup.'),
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
      subtitle: shell.isLive
          ? 'Profile, language and session'
          : 'Profile, language and demo controls',
      children: [
        PremiumCard(
          child: Row(
            children: [
              AvatarBadge(
                initials: shell.isLive && shell.session?.user != null
                    ? shell.session!.user!.displayName
                        .split(' ')
                        .map((e) => e.isEmpty ? '' : e[0])
                        .take(2)
                        .join()
                        .toUpperCase()
                    : 'FR',
                size: 54,
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Obx(
                  () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shell.isLive
                            ? (shell.session?.user?.displayName ?? 'User')
                            : 'Demo user',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        shell.isLive
                            ? '${shell.role.value.label} · ${shell.session?.user?.email ?? ''}'
                            : '${shell.role.value.label} · Demo Care Clinic',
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
        if (!shell.isLive)
          const SectionHeader(
            title: 'Demo role switcher',
            subtitle:
                'Judge each role UI here. Live app role comes from login.',
          ),
        const SizedBox(height: Space.md),
        if (!shell.isLive)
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
    );
  }
}

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = Get.find<ClinicData>();
    return ClinicPage(
      title: 'notifications'.tr,
      subtitle: data.isLive
          ? 'Queue, reminder and result notifications'
          : 'Demo notification centre',
      children: [
        if (!data.isLive)
          StateView.empty(title: 'No notifications in demo mode')
        else
          Obx(() {
            final items = data.notifications.toList();
            if (items.isEmpty) {
              return StateView.empty(title: 'No notifications yet');
            }
            return Column(
              children: [
                for (final item in items) ...[
                  PremiumCard(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_rounded,
                          color: ClinicColors.tealDark,
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${item.channel} · ${item.status}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.md),
                ],
              ],
            );
          }),
      ],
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
          );
      showClinicSnack('Invitation sent to ${email.text.trim()}.');
      await _load();
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'staff_roles'.tr,
      subtitle: 'Access is permission-checked on the server',
      children: [
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_staff.isEmpty)
          StateView.empty(title: 'No staff yet')
        else
          PremiumCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _staff.length; i++) ...[
                  ListTile(
                    minTileHeight: 68,
                    leading: AvatarBadge(
                      initials:
                          '${_staff[i]['displayName'] ?? 'S'}'.substring(0, 1),
                      size: 46,
                    ),
                    title: Text('${_staff[i]['displayName'] ?? 'Staff'}'),
                    subtitle: Text(
                      '${_staff[i]['email'] ?? ''} · ${(_staff[i]['roles'] as List?)?.map((r) => (r as Map)['role']).join(', ') ?? ''}',
                    ),
                    trailing: StatusChip(
                      label: '${_staff[i]['status'] ?? 'active'}',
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
      title: 'Departments & rooms',
      subtitle: 'Live facility structure',
      children: [
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else ...[
          const SectionHeader(title: 'Departments'),
          const SizedBox(height: Space.md),
          if (_departments.isEmpty)
            StateView.empty(title: 'No departments yet')
          else
            for (final department in _departments) ...[
              PremiumCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.apartment_rounded),
                  title: Text('${department['name'] ?? 'Department'}'),
                  subtitle: Text('${department['code'] ?? ''}'),
                ),
              ),
              const SizedBox(height: Space.md),
            ],
          const SectionHeader(title: 'Rooms'),
          const SizedBox(height: Space.md),
          if (_rooms.isEmpty)
            StateView.empty(title: 'No rooms yet')
          else
            for (final room in _rooms) ...[
              PremiumCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.meeting_room_rounded),
                  title: Text('${room['name'] ?? 'Room'}'),
                  subtitle: Text('${room['code'] ?? ''}'),
                ),
              ),
              const SizedBox(height: Space.md),
            ],
        ],
      ],
    );
  }
}
