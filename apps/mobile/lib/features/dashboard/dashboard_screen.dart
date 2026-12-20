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

/// Aurora command centre: one ink-navy hero carries the whole clinic
/// pulse (today ring, waiting, serving, next token, primary action);
/// everything below is equal tiles and a queue timeline, never a dump.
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
    final totalToday =
        live ? metric(['appointments', 'total'], appointments.length) : 24;

    final quickActions = <Widget>[
      if (role.canBook)
        _QuickAction(
          icon: Icons.person_add_rounded,
          label: 'register_patient'.tr,
          caption: 'New patient record',
          gradient: const [ClinicColors.tealDark, ClinicColors.mint],
          onTap: () => Get.to<void>(() => const PatientRegistrationScreen()),
        ),
      if (role.canBook)
        _QuickAction(
          icon: Icons.event_rounded,
          label: 'book_appointment'.tr,
          caption: 'Pick a free slot',
          gradient: const [ClinicColors.blue, ClinicColors.sky],
          onTap: () => Get.to<void>(() => const BookingScreen()),
        ),
      if (role.canQueueManage)
        _QuickAction(
          icon: Icons.campaign_rounded,
          label: 'call_next'.tr,
          caption: 'Open the live queue',
          gradient: const [ClinicColors.amber, ClinicColors.gold],
          onTap: () => shell.goToTab(ShellTab.queue),
        ),
      _QuickAction(
        icon: Icons.tv_rounded,
        label: 'Waiting display',
        caption: 'Tokens only, no names',
        gradient: const [ClinicColors.violet, ClinicColors.blue],
        onTap: () => Get.to<void>(() => const WaitingDisplayScreen()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GreetingRow(
          greeting: live && shell.session?.user != null
              ? 'Good evening, ${shell.session!.user!.displayName}'
              : 'good_evening'.tr,
          subtitle: live
              ? (data.online.value
                  ? 'Live clinic data'
                  : 'Offline — last known data')
              : 'Dr. Rahman · Demo Care Clinic',
          initials: live && shell.session?.user != null
              ? shell.session!.user!.displayName
                  .trim()
                  .split(RegExp(r'\s+'))
                  .take(2)
                  .map((p) => p.isEmpty ? '' : p[0])
                  .join()
                  .toUpperCase()
              : 'FR',
          onBell: () => shell.goToTab(ShellTab.more),
        ),
        const SizedBox(height: Space.lg),
        AnimatedEntrance(
          child: _NowServingCard(
            completed: completedCount,
            total: totalToday,
            waiting: live ? waitingCount : 6,
            serving: live ? servingCount : 3,
            nextToken: next?.token,
            nextDetail: next == null
                ? 'Check in a patient to start the queue'
                : '${next.practitionerName} · ${next.room}',
            nextStatus: next?.status,
            primaryLabel: role.canQueueManage
                ? 'call_next'.tr
                : role.canBook
                    ? 'book_appointment'.tr
                    : null,
            primaryIcon: role.canQueueManage
                ? Icons.campaign_rounded
                : Icons.event_rounded,
            onPrimary: role.canQueueManage
                ? () => shell.goToTab(ShellTab.queue)
                : role.canBook
                    ? () => Get.to<void>(() => const BookingScreen())
                    : null,
            onNextTap: role.canQueueManage
                ? () => shell.goToTab(ShellTab.queue)
                : null,
          ),
        ),
        const SizedBox(height: Space.lg),
        AnimatedEntrance(
          delay: const Duration(milliseconds: 60),
          child: EqualMetricRow(
            left: MetricCard(
              label: 'appointments'.tr,
              value: '$totalToday',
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
        ),
        const SizedBox(height: Space.md),
        AnimatedEntrance(
          delay: const Duration(milliseconds: 110),
          child: EqualMetricRow(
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
        ),
        if (role.canBilling) ...[
          const SizedBox(height: Space.md),
          AnimatedEntrance(
            delay: const Duration(milliseconds: 160),
            child: EqualMetricRow(
              left: MetricCard(
                label: 'revenue_today'.tr,
                value: formatMoney(
                  live
                      ? metric(
                          [
                            'revenue',
                            'netMinor',
                          ],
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
          ),
        ],
        const SizedBox(height: Space.xl),
        SectionHeader(title: 'quick_actions'.tr),
        const SizedBox(height: Space.md),
        AnimatedEntrance(
          delay: const Duration(milliseconds: 200),
          child: _EqualTileGrid(tiles: quickActions),
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'queue_snapshot'.tr,
          subtitle: live
              ? 'Live WebSocket sync · ${data.queueConnection.value.name}'
              : 'Demo queue snapshot',
          actionLabel: role.canQueueManage ? 'Open queue' : null,
          onAction:
              role.canQueueManage ? () => shell.goToTab(ShellTab.queue) : null,
        ),
        const SizedBox(height: Space.md),
        AnimatedEntrance(
          delay: const Duration(milliseconds: 240),
          child: queue.isEmpty
              ? StateView.empty(title: 'No one in queue yet')
              : PremiumCard(
                  padding: const EdgeInsets.fromLTRB(
                    Space.lg,
                    Space.lg,
                    Space.lg,
                    Space.sm,
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < queue.length; i++)
                        _QueueTimelineRow(
                          entry: queue[i],
                          showName: role.canClinical || role.canQueueManage,
                          isLast: i == queue.length - 1,
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Two-column grid where every tile in a row shares one height.
class _EqualTileGrid extends StatelessWidget {
  const _EqualTileGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: Space.md),
                Expanded(
                  child: i + 1 < tiles.length
                      ? tiles[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          if (i + 2 < tiles.length) const SizedBox(height: Space.md),
        ],
      ],
    );
  }
}

/// Now-serving / next-token card FIRST — the one thing staff need —
/// clean white card, small teal accent, no aurora hero block.
class _NowServingCard extends StatelessWidget {
  const _NowServingCard({
    required this.completed,
    required this.total,
    required this.waiting,
    required this.serving,
    required this.nextToken,
    required this.nextDetail,
    required this.nextStatus,
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    required this.onNextTap,
  });

  final int completed;
  final int total;
  final int waiting;
  final int serving;
  final String? nextToken;
  final String nextDetail;
  final QueueStatus? nextStatus;
  final String? primaryLabel;
  final IconData primaryIcon;
  final VoidCallback? onPrimary;
  final VoidCallback? onNextTap;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: ClinicColors.teal,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'now_serving'.tr.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: ClinicColors.slate,
                  ),
                ),
              ),
              if (nextStatus != null) StatusChip.queue(nextStatus!),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        nextToken ?? '—',
                        style: const TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          height: 1,
                          color: ClinicColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      nextDetail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ClinicColors.slate,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$completed / $total',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: ClinicColors.tealDark,
                    ),
                  ),
                  const Text(
                    'visits done',
                    style: TextStyle(fontSize: 12, color: ClinicColors.slate),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              _MiniStat(
                icon: Icons.hourglass_top_rounded,
                value: '$waiting',
                label: 'waiting'.tr,
              ),
              const SizedBox(width: Space.sm),
              _MiniStat(
                icon: Icons.medical_services_rounded,
                value: '$serving',
                label: 'serving'.tr,
              ),
              const SizedBox(width: Space.sm),
              _MiniStat(
                icon: Icons.confirmation_number_rounded,
                value: nextToken ?? '—',
                label: 'next_token'.tr,
              ),
            ],
          ),
          if (primaryLabel != null) ...[
            const SizedBox(height: Space.lg),
            PrimaryButton(
              label: primaryLabel!,
              icon: primaryIcon,
              onPressed: onPrimary,
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.icon,
    required this.value,
    required this.label,
  });
  final IconData icon;
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.md,
        ),
        decoration: BoxDecoration(
          color: ClinicColors.tealSoft.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(Radii.inner),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: ClinicColors.tealDark),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                ),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: ClinicColors.slate),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.caption,
    required this.gradient,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String caption;
  final List<Color> gradient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: PremiumCard(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: gradient,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: gradient.first.withValues(alpha: 0.34),
                        blurRadius: 14,
                        offset: const Offset(0, 7),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: Colors.white, size: 24),
                ),
                const Spacer(),
                const Icon(
                  Icons.arrow_outward_rounded,
                  size: 17,
                  color: ClinicColors.slate,
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14.5,
                color: ClinicColors.ink,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ClinicColors.slate,
                fontSize: 11.5,
                height: 1.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Queue snapshot as a timeline: status node on a rail, never a bare list.
class _QueueTimelineRow extends StatelessWidget {
  const _QueueTimelineRow({
    required this.entry,
    required this.showName,
    required this.isLast,
  });

  final QueueEntry entry;
  final bool showName;
  final bool isLast;

  List<Color> get _nodeGradient => switch (entry.status) {
        QueueStatus.serving => const [ClinicColors.tealDark, ClinicColors.mint],
        QueueStatus.called => const [ClinicColors.amber, ClinicColors.gold],
        QueueStatus.completed => const [ClinicColors.green, ClinicColors.mint],
        QueueStatus.skipped => const [ClinicColors.violet, ClinicColors.blue],
        QueueStatus.cancelled => const [ClinicColors.red, ClinicColors.amber],
        QueueStatus.waiting => const [ClinicColors.blue, ClinicColors.sky],
      };

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 52,
            child: Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _nodeGradient,
                    ),
                    borderRadius: BorderRadius.circular(17),
                    boxShadow: [
                      BoxShadow(
                        color: _nodeGradient.first.withValues(alpha: 0.30),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      entry.token,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2.5,
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: ClinicColors.cardBorder,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? Space.sm : Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    showName ? entry.patientName : 'Token ${entry.token}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      color: ClinicColors.ink,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.practitionerName} · ${entry.room}'
                    '${entry.priority ? ' · Priority' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: Space.sm),
                  StatusChip.queue(entry.status),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
