import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Queue: a live board, not a list. Aurora serving hero with the
/// call-next action inside it, priority-aware token cards with one
/// primary action each, and a cinematic privacy-safe waiting display.
class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  late List<QueueEntry> _entries = DemoClinicData.instance.entries();

  Future<void> _setStatus(
    QueueEntry entry,
    QueueStatus status,
    String message,
  ) async {
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      final action = switch (status) {
        QueueStatus.called => 'recall',
        QueueStatus.serving => 'serving',
        QueueStatus.completed => 'complete',
        QueueStatus.skipped => 'skip',
        _ => null,
      };
      if (action == null) return;
      try {
        await data.repositories.queueEntryAction(entry.id, action);
        await data.refreshQueue();
        await data.refreshAppointments();
        showClinicSnack(message.replaceAll(' (demo)', ''));
      } on ApiException catch (e) {
        showClinicSnack(e.message);
      }
      return;
    }
    setState(() {
      _entries = [
        for (final e in _entries)
          if (e.id == entry.id)
            e.copyWith(
              status: status,
              recallCount: status == QueueStatus.called &&
                      entry.status == QueueStatus.called
                  ? entry.recallCount + 1
                  : entry.recallCount,
            )
          else
            e,
      ];
    });
    showClinicSnack(message);
  }

  Future<void> _callNext() async {
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      final queueId = data.queue
          .where(
            (e) =>
                e.status == QueueStatus.waiting ||
                e.status == QueueStatus.skipped,
          )
          .map((e) => e.queueId)
          .firstOrNull;
      if (queueId == null || queueId.isEmpty) {
        showClinicSnack('No one is waiting.');
        return;
      }
      try {
        await data.repositories.callNext(queueId);
        await data.refreshQueue();
        showClinicSnack('Next patient called.');
      } on ApiException catch (e) {
        showClinicSnack(e.message);
      }
      return;
    }
    final waiting = _entries
        .where(
          (e) =>
              e.status == QueueStatus.waiting ||
              e.status == QueueStatus.skipped,
        )
        .toList()
      ..sort((a, b) {
        if (a.priority != b.priority) return a.priority ? -1 : 1;
        if (a.status != b.status) {
          return a.status == QueueStatus.waiting ? -1 : 1;
        }
        return a.token.compareTo(b.token);
      });
    if (waiting.isEmpty) {
      showClinicSnack('No one is waiting.');
      return;
    }
    _setStatus(
      waiting.first,
      QueueStatus.called,
      'Token ${waiting.first.token} called (demo).',
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      if (!Get.find<ShellController>().can('queue.manage')) {
        return StateView.permission();
      }
      return Obx(() {
        _entries = data.queue.toList();
        return _body(context, role);
      });
    }
    if (!role.canQueueManage) return StateView.permission();
    return _body(context, role);
  }

  Widget _body(BuildContext context, ClinicRole role) {
    final serving = _entries.where((e) => e.status == QueueStatus.serving);
    final waitingCount =
        _entries.where((e) => e.status == QueueStatus.waiting).length;
    final calledCount =
        _entries.where((e) => e.status == QueueStatus.called).length;
    final skippedCount =
        _entries.where((e) => e.status == QueueStatus.skipped).length;
    final nextUp = _entries
        .where(
          (e) =>
              e.status == QueueStatus.waiting ||
              e.status == QueueStatus.skipped,
        )
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(
          title: 'queue'.tr,
          actionIcon: Icons.tv_rounded,
          actionTooltip: 'waiting_display'.tr,
          onAction: () => Get.to<void>(() => const WaitingDisplayScreen()),
          subtitle: Get.find<ClinicData>().isLive
              ? 'Live queue · sync ${Get.find<ClinicData>().queueConnection.value.name}'
              : 'Dr. Farhana Rahman · Room 3 · demo queue',
        ),
        const SizedBox(height: Space.lg),
        AnimatedEntrance(
          child: _ServingHero(
            serving: serving.firstOrNull,
            waiting: waitingCount,
            called: calledCount,
            skipped: skippedCount,
            nextToken: nextUp?.token,
            onCallNext: _callNext,
          ),
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'Tokens',
          subtitle: _entries.isEmpty
              ? 'Check in a patient to start the queue'
              : '${_entries.length} in today\'s queue · priority first',
        ),
        const SizedBox(height: Space.md),
        if (_entries.isEmpty)
          StateView.empty(title: 'No one in queue yet')
        else
          for (var i = 0; i < _entries.length; i++) ...[
            AnimatedEntrance(
              delay: Duration(milliseconds: 45 * i),
              child: _TokenCard(
                entry: _entries[i],
                actions: _entries[i].status == QueueStatus.completed ||
                        _entries[i].status == QueueStatus.cancelled
                    ? null
                    : _actionsFor(_entries[i], serving),
              ),
            ),
            const SizedBox(height: Space.md),
          ],
        const SizedBox(height: Space.sm),
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: ClinicColors.navy,
              side: const BorderSide(color: ClinicColors.cardBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.inner),
              ),
              textStyle: const TextStyle(
                fontFamily: 'Roboto',
                fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            onPressed: () => Get.to<void>(() => const WaitingDisplayScreen()),
            icon: const Icon(Icons.tv_rounded, size: 21),
            label: const Text(
              'Open waiting-room display',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }

  /// One primary action per token; skip/recall stay quiet.
  Widget _actionsFor(QueueEntry entry, Iterable<QueueEntry> serving) {
    final primary = switch (entry.status) {
      QueueStatus.serving => (
          icon: Icons.task_alt_rounded,
          label: 'completed'.tr,
          onTap: () => _setStatus(
                entry,
                QueueStatus.completed,
                'Token ${entry.token} completed (demo).',
              ),
        ),
      QueueStatus.called || QueueStatus.waiting => (
          icon: Icons.medical_services_rounded,
          label: 'Start serving',
          onTap: serving.isNotEmpty && serving.first.id != entry.id
              ? null
              : () => _setStatus(
                    entry,
                    QueueStatus.serving,
                    'Token ${entry.token} now serving (demo).',
                  ),
        ),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (primary != null)
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ClinicColors.tealDark,
                foregroundColor: Colors.white,
                disabledBackgroundColor: ClinicColors.cardBorder,
                disabledForegroundColor: ClinicColors.slate,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.inner),
                ),
                textStyle: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              onPressed: primary.onTap,
              icon: Icon(primary.icon, size: 20),
              label: Text(
                primary.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        if (entry.status == QueueStatus.called ||
            entry.status == QueueStatus.waiting) ...[
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (entry.status == QueueStatus.called)
                _QuietAction(
                  icon: Icons.campaign_rounded,
                  label: 'Recall',
                  color: ClinicColors.amber,
                  onTap: () => _setStatus(
                    entry,
                    QueueStatus.called,
                    'Token ${entry.token} recalled (demo).',
                  ),
                ),
              _QuietAction(
                icon: Icons.skip_next_rounded,
                label: 'Skip',
                onTap: () => _setStatus(
                  entry,
                  QueueStatus.skipped,
                  'Token ${entry.token} skipped, not lost (demo).',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ServingHero extends StatelessWidget {
  const _ServingHero({
    required this.serving,
    required this.waiting,
    required this.called,
    required this.skipped,
    required this.nextToken,
    required this.onCallNext,
  });

  final QueueEntry? serving;
  final int waiting;
  final int called;
  final int skipped;
  final String? nextToken;
  final VoidCallback onCallNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: heroGradient,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.32),
            blurRadius: 30,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Stack(
          children: [
            const Positioned.fill(child: PulseMotif(opacity: 0.9)),
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: ClinicColors.mint,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    'serving'.tr.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.80,
                                      ),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: Space.sm),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                serving?.token ?? '—',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 56,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.2,
                                  height: 1,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              serving == null
                                  ? 'No one is being served yet'
                                  : '${serving!.patientName} · ${serving!.room}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.86),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Column(
                        children: [
                          _HeroCount(value: '$waiting', label: 'waiting'.tr),
                          const SizedBox(height: Space.sm),
                          _HeroCount(
                            value: '$called',
                            label: 'called'.tr,
                            amber: called > 0,
                          ),
                          const SizedBox(height: Space.sm),
                          _HeroCount(value: '$skipped', label: 'skipped'.tr),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  SizedBox(
                    height: 60,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: ClinicColors.navy,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Radii.inner),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: 'Roboto',
                          fontFamilyFallback: [
                            'Noto Sans Bengali',
                            'sans-serif',
                          ],
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onPressed: onCallNext,
                      icon: const Icon(Icons.campaign_rounded, size: 23),
                      label: Text(
                        nextToken == null
                            ? 'call_next'.tr
                            : '${'call_next'.tr} · $nextToken',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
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

class _HeroCount extends StatelessWidget {
  const _HeroCount({
    required this.value,
    required this.label,
    this.amber = false,
  });

  final String value;
  final String label;
  final bool amber;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.sm,
        vertical: Space.sm,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: amber ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(
          color: amber
              ? ClinicColors.gold.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.22),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  color: amber ? ClinicColors.gold : Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TokenCard extends StatelessWidget {
  const _TokenCard({required this.entry, required this.actions});

  final QueueEntry entry;
  final Widget? actions;

  List<Color> get _tokenGradient => switch (entry.status) {
        QueueStatus.serving => const [ClinicColors.tealDark, ClinicColors.mint],
        QueueStatus.called => const [ClinicColors.amber, ClinicColors.gold],
        QueueStatus.completed => const [ClinicColors.green, ClinicColors.mint],
        QueueStatus.skipped => const [ClinicColors.violet, ClinicColors.blue],
        QueueStatus.cancelled => const [ClinicColors.red, ClinicColors.amber],
        QueueStatus.waiting => const [ClinicColors.blue, ClinicColors.sky],
      };

  @override
  Widget build(BuildContext context) {
    final highlighted = entry.status == QueueStatus.serving ||
        entry.status == QueueStatus.called;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFF8FBFD)],
        ),
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(
          color: highlighted
              ? _tokenGradient.first.withValues(alpha: 0.55)
              : ClinicColors.cardBorder,
          width: highlighted ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: (highlighted ? _tokenGradient.first : ClinicColors.navy)
                .withValues(alpha: highlighted ? 0.18 : 0.06),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 66,
                  constraints: const BoxConstraints(minHeight: 66),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: Space.sm,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _tokenGradient,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: _tokenGradient.first.withValues(alpha: 0.32),
                        blurRadius: 14,
                        offset: const Offset(0, 7),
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
                        fontSize: 18,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.patientName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: ClinicColors.ink,
                          letterSpacing: -0.2,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${entry.practitionerName} · ${entry.room}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          StatusChip.queue(entry.status),
                          if (entry.priority)
                            const _MetaChip(
                              icon: Icons.priority_high_rounded,
                              label: 'Priority',
                              color: ClinicColors.amber,
                              soft: ClinicColors.amberSoft,
                            ),
                          if (entry.recallCount > 0)
                            _MetaChip(
                              icon: Icons.campaign_rounded,
                              label: 'Recalled ${entry.recallCount}×',
                              color: ClinicColors.violet,
                              soft: ClinicColors.violetSoft,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (actions != null) ...[
              const SizedBox(height: Space.lg),
              actions!,
            ],
          ],
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.soft,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuietAction extends StatelessWidget {
  const _QuietAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = ClinicColors.slate,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.pill),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
            decoration: BoxDecoration(
              color: ClinicColors.surface,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: ClinicColors.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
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

/// Privacy-safe display: token, doctor and room only. Patient names,
/// phone numbers and clinical data never appear here.
class WaitingDisplayScreen extends StatelessWidget {
  const WaitingDisplayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      return Obx(
        () => _display(
          context,
          data.queue.where((e) => e.status != QueueStatus.completed).toList(),
        ),
      );
    }
    return _display(
      context,
      DemoClinicData.instance
          .entries()
          .where((e) => e.status != QueueStatus.completed)
          .toList(),
    );
  }

  Widget _display(BuildContext context, List<QueueEntry> entries) {
    final serving = entries.where((e) => e.status == QueueStatus.serving);
    final called = entries.where((e) => e.status == QueueStatus.called);
    final waiting = entries.where(
      (e) => e.status == QueueStatus.waiting || e.status == QueueStatus.skipped,
    );
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: heroGradient),
        child: Stack(
          children: [
            const Positioned.fill(child: PulseMotif(opacity: 0.9)),
            SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(Space.xl),
                children: [
                  Row(
                    children: [
                      const BrandMark(size: 48),
                      const SizedBox(width: Space.md),
                      const Expanded(
                        child: Text(
                          'ClinicFlow',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.28),
                          ),
                        ),
                        child: IconButton(
                          tooltip: 'Close display',
                          constraints: const BoxConstraints(
                            minWidth: 52,
                            minHeight: 52,
                          ),
                          onPressed: () => Get.back<void>(),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xxl),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: ClinicColors.mint,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'NOW SERVING',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.4,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: Space.xxl,
                      horizontal: Space.lg,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: 0.18),
                          Colors.white.withValues(alpha: 0.05),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(38),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.34),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: ClinicColors.mint.withValues(alpha: 0.24),
                          blurRadius: 48,
                          offset: const Offset(0, 20),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        _PulseRings(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              serving.isEmpty ? '—' : serving.first.token,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 92,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -2,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: Space.lg),
                        Text(
                          serving.isEmpty
                              ? 'Please wait — you will be called soon'
                              : '${serving.first.practitionerName} · ${serving.first.room}',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.90),
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  if (called.isNotEmpty) ...[
                    _DisplayPanel(
                      label: 'called'.tr,
                      hint: 'Please come to the room now',
                      tokens: called.map((e) => e.token).toList(),
                      highlight: true,
                    ),
                    const SizedBox(height: Space.md),
                  ],
                  _DisplayPanel(
                    label: 'waiting'.tr,
                    hint: 'Your token will move up here',
                    tokens: waiting.map((e) => e.token).toList(),
                  ),
                  const SizedBox(height: Space.xl),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.lg,
                      vertical: Space.md,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.lock_rounded,
                          size: 15,
                          color: Colors.white.withValues(alpha: 0.80),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            'Token numbers only — patient names are never shown here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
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

/// Animated expanding rings behind the serving token, sized to the
/// available width so they never overflow a 360dp phone.
class _PulseRings extends StatefulWidget {
  const _PulseRings({required this.child});

  final Widget child;

  @override
  State<_PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<_PulseRings>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxSize = constraints.maxWidth.clamp(160.0, 280.0);
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return SizedBox(
              width: maxSize,
              height: maxSize * 0.74,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (var i = 0; i < 3; i++)
                    Builder(
                      builder: (context) {
                        final t = (_controller.value + i / 3) % 1.0;
                        final size = maxSize * (0.58 + 0.42 * t);
                        return Container(
                          width: size,
                          height: size * 0.74,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: ClinicColors.mint.withValues(
                                alpha: 0.36 * (1 - t),
                              ),
                              width: 2,
                            ),
                          ),
                        );
                      },
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: child,
                  ),
                ],
              ),
            );
          },
          child: widget.child,
        );
      },
    );
  }
}

class _DisplayPanel extends StatelessWidget {
  const _DisplayPanel({
    required this.label,
    required this.hint,
    required this.tokens,
    this.highlight = false,
  });

  final String label;
  final String hint;
  final List<String> tokens;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: highlight
            ? ClinicColors.amber.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: highlight
              ? ClinicColors.gold.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                highlight
                    ? Icons.campaign_rounded
                    : Icons.hourglass_top_rounded,
                size: 17,
                color: highlight ? ClinicColors.gold : ClinicColors.mint,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            hint,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (tokens.isEmpty)
                Text(
                  '—',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              for (final token in tokens)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    gradient: highlight
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [ClinicColors.amber, ClinicColors.gold],
                          )
                        : null,
                    color:
                        highlight ? null : Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(Radii.pill),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                    boxShadow: highlight
                        ? [
                            BoxShadow(
                              color: ClinicColors.amber.withValues(alpha: 0.40),
                              blurRadius: 16,
                              offset: const Offset(0, 8),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    token,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
