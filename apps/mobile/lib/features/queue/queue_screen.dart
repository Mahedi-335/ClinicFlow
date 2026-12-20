import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'queue'.tr,
          subtitle: Get.find<ClinicData>().isLive
              ? 'Live queue · sync ${Get.find<ClinicData>().queueConnection.value.name}'
              : 'Dr. Farhana Rahman · Room 3 · demo queue',
        ),
        const SizedBox(height: Space.lg),
        Container(
          decoration: BoxDecoration(
            gradient: heroGradient,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: ClinicColors.navy.withValues(alpha: 0.28),
                blurRadius: 26,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                const Positioned.fill(child: PulseMotif()),
                Padding(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'serving'.tr.toUpperCase(),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              serving.isEmpty ? '—' : serving.first.token,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: ClinicColors.navy,
                          minimumSize: const Size(48, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: _callNext,
                        icon: const Icon(Icons.campaign_rounded),
                        label: Text('call_next'.tr),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        for (final entry in _entries) ...[
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        gradient: entry.status == QueueStatus.called
                            ? const LinearGradient(
                                colors: [
                                  ClinicColors.amberSoft,
                                  ClinicColors.goldSoft,
                                ],
                              )
                            : const LinearGradient(
                                colors: [
                                  ClinicColors.tealSoft,
                                  ClinicColors.mintSoft,
                                ],
                              ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: (entry.status == QueueStatus.called
                                  ? ClinicColors.amber
                                  : ClinicColors.teal)
                              .withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        entry.token,
                        style: const TextStyle(
                          color: ClinicColors.tealDark,
                          fontWeight: FontWeight.w800,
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${entry.practitionerName} · ${entry.room}'
                            '${entry.priority ? ' · Priority' : ''}'
                            '${entry.recallCount > 0 ? ' · Recalled ${entry.recallCount}×' : ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    StatusChip.queue(entry.status),
                  ],
                ),
                if (entry.status != QueueStatus.completed &&
                    entry.status != QueueStatus.cancelled) ...[
                  const SizedBox(height: Space.lg),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      if (entry.status == QueueStatus.called)
                        FilledButton.tonalIcon(
                          onPressed: () => _setStatus(
                            entry,
                            QueueStatus.called,
                            'Token ${entry.token} recalled (demo).',
                          ),
                          icon: const Icon(Icons.campaign_rounded),
                          label: const Text('Recall'),
                        ),
                      if (entry.status == QueueStatus.called ||
                          entry.status == QueueStatus.waiting)
                        FilledButton.tonalIcon(
                          onPressed:
                              serving.isNotEmpty && serving.first.id != entry.id
                                  ? null
                                  : () => _setStatus(
                                        entry,
                                        QueueStatus.serving,
                                        'Token ${entry.token} now serving (demo).',
                                      ),
                          icon: const Icon(Icons.medical_services_rounded),
                          label: const Text('Start serving'),
                        ),
                      if (entry.status == QueueStatus.serving)
                        FilledButton.tonalIcon(
                          onPressed: () => _setStatus(
                            entry,
                            QueueStatus.completed,
                            'Token ${entry.token} completed (demo).',
                          ),
                          icon: const Icon(Icons.task_alt_rounded),
                          label: Text('completed'.tr),
                        ),
                      if (entry.status == QueueStatus.waiting ||
                          entry.status == QueueStatus.called)
                        OutlinedButton.icon(
                          onPressed: () => _setStatus(
                            entry,
                            QueueStatus.skipped,
                            'Token ${entry.token} skipped, not lost (demo).',
                          ),
                          icon: const Icon(Icons.skip_next_rounded),
                          label: const Text('Skip'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        OutlinedButton.icon(
          onPressed: () => Get.to<void>(() => const WaitingDisplayScreen()),
          icon: const Icon(Icons.tv_rounded),
          label: const Text('Open waiting-room display'),
        ),
      ],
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
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close display',
                        onPressed: () => Get.back<void>(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xxl),
                  Text(
                    'NOW SERVING',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: Space.xxl,
                      horizontal: Space.xl,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: 0.18),
                          Colors.white.withValues(alpha: 0.06),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(36),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.34),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: ClinicColors.mint.withValues(alpha: 0.22),
                          blurRadius: 44,
                          offset: const Offset(0, 18),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        _PulseRings(
                          child: Text(
                            serving.isEmpty ? '—' : serving.first.token,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 84,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1,
                              height: 1,
                            ),
                          ),
                        ),
                        const SizedBox(height: Space.lg),
                        Text(
                          serving.isEmpty
                              ? 'Please wait'
                              : '${serving.first.practitionerName} · ${serving.first.room}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  if (called.isNotEmpty)
                    _DisplayRow(
                      label: 'called'.tr,
                      tokens: called.map((e) => e.token).toList(),
                      highlight: true,
                    ),
                  const SizedBox(height: Space.lg),
                  _DisplayRow(
                    label: 'waiting'.tr,
                    tokens: waiting.map((e) => e.token).toList(),
                  ),
                  const SizedBox(height: Space.xl),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.lock_rounded,
                        size: 15,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Token numbers only — patient names are never shown here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 12.5,
                          ),
                        ),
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

/// Animated expanding rings behind the serving token.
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            for (var i = 0; i < 3; i++)
              Builder(
                builder: (context) {
                  final t = (_controller.value + i / 3) % 1.0;
                  final size = 150 + 110 * t;
                  return Container(
                    width: size,
                    height: size * 0.72,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color:
                            ClinicColors.mint.withValues(alpha: 0.34 * (1 - t)),
                        width: 2,
                      ),
                    ),
                  );
                },
              ),
            child!,
          ],
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
        child: widget.child,
      ),
    );
  }
}

class _DisplayRow extends StatelessWidget {
  const _DisplayRow({
    required this.label,
    required this.tokens,
    this.highlight = false,
  });

  final String label;
  final List<String> tokens;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.8),
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            if (tokens.isEmpty)
              Text(
                '—',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
              ),
            for (final token in tokens)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: highlight
                      ? ClinicColors.amber
                      : Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text(
                  token,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
