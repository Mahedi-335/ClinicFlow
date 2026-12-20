import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../appointments/appointments_screen.dart';
import '../patients/patients_screens.dart';
import '../queue/queue_screen.dart';
import '../shell/shell_controller.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ShellController>();
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      return Obx(() => _body(context, shell, live: true));
    }
    return _body(context, shell, live: false);
  }

  Widget _body(
    BuildContext context,
    ShellController shell, {
    required bool live,
  }) {
    final role = shell.role.value;
    final data = Get.find<ClinicData>();
    final queue =
        live ? data.queue.toList() : DemoClinicData.instance.entries();
    final appointments = live ? data.appointments.toList() : const [];
    final dashboard = data.dashboard;
    int metric(List<String> path, int fallback) {
      dynamic value = dashboard;
      for (final key in path) {
        if (value is Map) {
          value = value[key];
        } else {
          return fallback;
        }
      }
      return value is num ? value.toInt() : fallback;
    }

    final waitingCount = queue
        .where(
          (e) =>
              e.status == QueueStatus.waiting ||
              e.status == QueueStatus.called ||
              e.status == QueueStatus.skipped,
        )
        .length;
    final servingCount =
        queue.where((e) => e.status == QueueStatus.serving).length;
    final completedCount = live
        ? appointments
            .where((a) => a.status == AppointmentStatus.completed)
            .length
        : 15;
    final next = queue.isEmpty
        ? null
        : queue.firstWhere(
            (entry) => entry.status == QueueStatus.called,
            orElse: () => queue.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'today'.tr,
          subtitle: live
              ? (data.online.value
                  ? 'Live clinic data'
                  : 'Offline — last known data')
              : 'demo_note'.tr,
        ),
        const SizedBox(height: Space.lg),
        AnimatedEntrance(
          child: _TodayHero(
            completed: completedCount,
            total: live
                ? metric(['appointments', 'total'], appointments.length)
                : 24,
            waiting: live ? waitingCount : 6,
            serving: live ? servingCount : 3,
          ),
        ),
        const SizedBox(height: Space.md),
        EqualMetricRow(
          left: MetricCard(
            label: 'appointments'.tr,
            value: live
                ? '${metric(
                    [
                      'appointments',
                      'total',
                    ],
                    appointments.length,
                  )}'
                : '24',
            icon: Icons.calendar_month_rounded,
            trend: const [0.3, 0.45, 0.4, 0.62, 0.58, 0.8],
          ),
          right: MetricCard(
            label: 'waiting'.tr,
            value: live ? '$waitingCount' : '6',
            icon: Icons.hourglass_top_rounded,
            accent: ClinicColors.blue,
            soft: ClinicColors.blueSoft,
            trend: const [0.7, 0.55, 0.62, 0.4, 0.35, 0.28],
          ),
        ),
        const SizedBox(height: Space.md),
        EqualMetricRow(
          left: MetricCard(
            label: 'in_consultation'.tr,
            value: live ? '$servingCount' : '3',
            icon: Icons.medical_services_rounded,
            accent: ClinicColors.amber,
            soft: ClinicColors.amberSoft,
            trend: const [0.25, 0.4, 0.35, 0.55, 0.5, 0.66],
          ),
          right: MetricCard(
            label: 'completed'.tr,
            value: '$completedCount',
            icon: Icons.task_alt_rounded,
            accent: ClinicColors.green,
            soft: ClinicColors.greenSoft,
            trend: const [0.15, 0.3, 0.42, 0.55, 0.72, 0.9],
          ),
        ),
        if (role.canBilling) ...[
          const SizedBox(height: Space.md),
          EqualMetricRow(
            left: MetricCard(
              label: 'revenue_today'.tr,
              value: formatMoney(
                live
                    ? metric(
                        ['revenue', 'netMinor'],
                        metric(['revenueMinor'], 0),
                      )
                    : 1845000,
              ),
              icon: Icons.payments_rounded,
              accent: ClinicColors.violet,
              soft: ClinicColors.violetSoft,
              trend: const [0.2, 0.35, 0.3, 0.52, 0.68, 0.85],
            ),
            right: MetricCard(
              label: 'outstanding'.tr,
              value: formatMoney(
                live
                    ? metric(
                        ['outstandingMinor'],
                        data.invoices.fold<int>(
                          0,
                          (sum, i) =>
                              sum + (i.balanceMinor > 0 ? i.balanceMinor : 0),
                        ),
                      )
                    : 326000,
              ),
              icon: Icons.account_balance_wallet_rounded,
              accent: ClinicColors.red,
              soft: ClinicColors.redSoft,
              trend: const [0.8, 0.72, 0.66, 0.5, 0.42, 0.3],
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        _NextTokenHero(
          token: next?.token,
          detail: next == null
              ? 'Check in a patient to start the queue'
              : '${next.practitionerName} · ${next.room}',
          status: next?.status,
          onTap:
              role.canQueueManage ? () => shell.goToTab(ShellTab.queue) : null,
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(title: 'quick_actions'.tr),
        const SizedBox(height: Space.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final tileWidth = (constraints.maxWidth - Space.md) / 2;
            Widget tile(Widget child) =>
                SizedBox(width: tileWidth, child: child);
            return Wrap(
              spacing: Space.md,
              runSpacing: Space.md,
              children: [
                if (role.canBook)
                  tile(
                    _QuickAction(
                      icon: Icons.person_add_rounded,
                      label: 'register_patient'.tr,
                      accent: ClinicColors.tealDark,
                      soft: ClinicColors.tealSoft,
                      onTap: () =>
                          Get.to<void>(() => const PatientRegistrationScreen()),
                    ),
                  ),
                if (role.canBook)
                  tile(
                    _QuickAction(
                      icon: Icons.event_rounded,
                      label: 'book_appointment'.tr,
                      accent: ClinicColors.blue,
                      soft: ClinicColors.blueSoft,
                      onTap: () => Get.to<void>(() => const BookingScreen()),
                    ),
                  ),
                if (role.canQueueManage)
                  tile(
                    _QuickAction(
                      icon: Icons.campaign_rounded,
                      label: 'call_next'.tr,
                      accent: ClinicColors.amber,
                      soft: ClinicColors.amberSoft,
                      onTap: () => shell.goToTab(ShellTab.queue),
                    ),
                  ),
                tile(
                  _QuickAction(
                    icon: Icons.tv_rounded,
                    label: 'Waiting display',
                    accent: ClinicColors.violet,
                    soft: ClinicColors.violetSoft,
                    onTap: () =>
                        Get.to<void>(() => const WaitingDisplayScreen()),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'queue_snapshot'.tr,
          subtitle: live
              ? 'Live WebSocket sync · ${data.queueConnection.value.name}'
              : 'Demo queue snapshot',
        ),
        const SizedBox(height: Space.md),
        PremiumCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < queue.length; i++) ...[
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: ClinicColors.tealSoft,
                    child: Text(
                      queue[i].token.split('-').last,
                      style: const TextStyle(
                        color: ClinicColors.tealDark,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  title: Text(
                    role.canClinical || role.canQueueManage
                        ? queue[i].patientName
                        : 'Token ${queue[i].token}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${queue[i].practitionerName} · ${queue[i].room}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: StatusChip.queue(queue[i].status),
                ),
                if (i < queue.length - 1) const Divider(indent: 72),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TodayHero extends StatelessWidget {
  const _TodayHero({
    required this.completed,
    required this.total,
    required this.waiting,
    required this.serving,
  });

  final int completed;
  final int total;
  final int waiting;
  final int serving;

  @override
  Widget build(BuildContext context) {
    final fraction = total == 0 ? 0.0 : completed / total;
    return Container(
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
            const Positioned.fill(child: PulseMotif(opacity: 0.8)),
            Row(
              children: [
                ProgressRing(
                  fraction: fraction,
                  center: '${(fraction * 100).round()}%',
                  caption: 'done',
                  size: 96,
                ),
                const SizedBox(width: Space.xl),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Clinic flow today',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$completed of $total visits completed',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          _HeroStat(
                            icon: Icons.hourglass_top_rounded,
                            label: '$waiting waiting',
                          ),
                          _HeroStat(
                            icon: Icons.medical_services_rounded,
                            label: '$serving serving',
                          ),
                        ],
                      ),
                    ],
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

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: ClinicColors.mint),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NextTokenHero extends StatelessWidget {
  const _NextTokenHero({
    required this.token,
    required this.detail,
    required this.status,
    required this.onTap,
  });

  final String? token;
  final String detail;
  final QueueStatus? status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: Container(
          padding: const EdgeInsets.all(Space.xl),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFFBF2), ClinicColors.goldSoft],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: ClinicColors.gold.withValues(alpha: 0.35),
            ),
            boxShadow: softShadow(0.08),
          ),
          child: Row(
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [ClinicColors.amber, ClinicColors.gold],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: ClinicColors.amber.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.confirmation_number_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      token == null
                          ? 'No one in queue'
                          : '${'next_token'.tr} $token',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (status != null) ...[
                const SizedBox(width: Space.sm),
                StatusChip.queue(status!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.accent,
    required this.soft,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final Color soft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: PremiumCard(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.lg),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: accent, size: 22),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: ClinicColors.ink,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
