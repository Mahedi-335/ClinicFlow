import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  late List<DiagnosticOrder> _orders =
      DemoClinicData.instance.diagnosticOrders();

  StatusChip _chip(String status) => switch (status) {
        'ordered' => const StatusChip(
            label: 'Ordered',
            icon: Icons.assignment_rounded,
            color: ClinicColors.violet,
            soft: ClinicColors.violetSoft,
          ),
        'collected' => const StatusChip(
            label: 'Collected',
            icon: Icons.science_rounded,
            color: ClinicColors.blue,
            soft: ClinicColors.blueSoft,
          ),
        'processing' => const StatusChip(
            label: 'Processing',
            icon: Icons.hourglass_top_rounded,
            color: ClinicColors.amber,
            soft: ClinicColors.amberSoft,
          ),
        'completed' => const StatusChip(
            label: 'Result entered',
            icon: Icons.fact_check_rounded,
            color: ClinicColors.tealDark,
            soft: ClinicColors.tealSoft,
          ),
        'reviewed' => StatusChip(
            label: 'reviewed'.tr,
            icon: Icons.verified_rounded,
            color: ClinicColors.green,
            soft: ClinicColors.greenSoft,
          ),
        _ => const StatusChip(
            label: 'Cancelled',
            icon: Icons.cancel_rounded,
            color: ClinicColors.red,
            soft: ClinicColors.redSoft,
          ),
      };

  Color _accent(DiagnosticOrder order) {
    if (order.flag == 'critical') return ClinicColors.red;
    return switch (order.status) {
      'ordered' => ClinicColors.violet,
      'collected' => ClinicColors.blue,
      'processing' => ClinicColors.amber,
      'completed' => ClinicColors.teal,
      'reviewed' => ClinicColors.green,
      _ => ClinicColors.red,
    };
  }

  Future<void> _advance(DiagnosticOrder order) async {
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      try {
        switch (order.status) {
          case 'ordered':
            await data.repositories.collectSpecimen(
              order.itemId,
              'SPEC-${DateTime.now().millisecondsSinceEpoch}',
            );
          case 'collected':
            await data.repositories.startProcessing(order.itemId);
          case 'processing':
            final value = await _askResultValue(order);
            if (value == null) return;
            await data.repositories.enterResult(order.itemId, value: value);
          case 'completed':
            if (order.resultId == null) {
              showClinicSnack('Result is not ready to authorize yet.');
              return;
            }
            await data.repositories.authorizeResult(order.resultId!);
          default:
            return;
        }
        await data.refreshDiagnostics();
        showClinicSnack('${order.testName} updated.');
      } on ApiException catch (e) {
        showClinicSnack(e.message);
      }
      return;
    }
    final next = switch (order.status) {
      'ordered' => order.copyWith(status: 'collected'),
      'collected' => order.copyWith(status: 'processing'),
      'processing' => order.copyWith(
          status: 'completed',
          resultValue: '7.8',
          unit: '%',
          flag: 'high',
          enteredBy: 'Lab Tech Rina',
        ),
      'completed' => order.copyWith(status: 'reviewed'),
      _ => order,
    };
    setState(() {
      _orders = [
        for (final o in _orders)
          if (o.id == order.id) next else o,
      ];
    });
    showClinicSnack(
      next.status == 'reviewed'
          ? 'Result authorized by a different person (demo).'
          : '${order.testName} moved to ${next.status} (demo).',
    );
  }

  Future<String?> _askResultValue(DiagnosticOrder order) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Enter ${order.testName} result'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Result value'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save result'),
          ),
        ],
      ),
    );
    return (value == null || value.isEmpty) ? null : value;
  }

  String? _actionLabel(String status) => switch (status) {
        'ordered' => 'Collect specimen',
        'collected' => 'Start processing',
        'processing' => 'Enter result',
        'completed' => 'Authorize result',
        _ => null,
      };

  IconData? _actionIcon(String status) => switch (status) {
        'ordered' => Icons.science_rounded,
        'collected' => Icons.biotech_rounded,
        'processing' => Icons.edit_note_rounded,
        'completed' => Icons.verified_rounded,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      if (!Get.find<ShellController>().canAny([
        'diagnostics.order',
        'diagnostics.result.enter',
        'diagnostics.result.authorize',
        'encounters.read',
      ])) {
        return StateView.permission();
      }
      return Obx(() {
        _orders = data.diagnosticOrders.toList();
        return _body(context, role);
      });
    }
    if (!role.canDiagnostics) return StateView.permission();
    return _body(context, role);
  }

  Widget _body(BuildContext context, ClinicRole role) {
    final active = _orders
        .where((o) => o.status != 'reviewed' && o.status != 'cancelled')
        .length;
    final critical = _orders.where((o) => o.flag == 'critical').length;
    final reviewed = _orders.where((o) => o.status == 'reviewed').length;
    final criticalOrders = _orders.where((o) => o.flag == 'critical').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(
          title: 'diagnostics'.tr,
          subtitle: 'Order → specimen → result → authorization',
        ),
        const SizedBox(height: Space.lg),
        // Equal KPI tiles: the lab at a glance.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: MetricCard(
                  label: 'active_orders'.tr,
                  value: '$active',
                  icon: Icons.biotech_rounded,
                  accent: ClinicColors.violet,
                  soft: ClinicColors.violetSoft,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: MetricCard(
                  label: 'critical'.tr,
                  value: '$critical',
                  icon: Icons.emergency_rounded,
                  accent: ClinicColors.red,
                  soft: ClinicColors.redSoft,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: MetricCard(
                  label: 'reviewed'.tr,
                  value: '$reviewed',
                  icon: Icons.verified_rounded,
                  accent: ClinicColors.green,
                  soft: ClinicColors.greenSoft,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        if (criticalOrders.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF8F1D12), ClinicColors.red],
              ),
              borderRadius: BorderRadius.circular(Radii.inner + 2),
              boxShadow: [
                BoxShadow(
                  color: ClinicColors.red.withValues(alpha: 0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Icon(
                    Icons.emergency_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${'critical'.tr.toUpperCase()} · $critical',
                        style: const TextStyle(
                          color: Color(0xFFFFD9D2),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        criticalOrders
                            .map((o) => '${o.testName} — ${o.patientName}')
                            .join('\n'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Ordering doctor notified. Authorize urgently.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        Container(
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            color: ClinicColors.blueSoft,
            borderRadius: BorderRadius.circular(Radii.inner),
            border: Border.all(
              color: ClinicColors.blue.withValues(alpha: 0.22),
            ),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_rounded, color: ClinicColors.blue),
              SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'The person who enters a result cannot authorize it. '
                  'Critical results notify the ordering doctor.',
                  style: TextStyle(
                    color: ClinicColors.blue,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        if (_orders.isEmpty)
          StateView.empty(title: 'No diagnostic orders yet')
        else
          for (var i = 0; i < _orders.length; i++) ...[
            AnimatedEntrance(
              delay: Duration(milliseconds: 50 * i),
              child: _orderCard(context, _orders[i]),
            ),
            const SizedBox(height: Space.md),
          ],
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          onPressed: () => showClinicSnack(
            Get.find<ClinicData>().isLive
                ? 'Order tests from the doctor workspace encounter.'
                : 'New diagnostic order form connects in Phase 9.',
          ),
          icon: const Icon(Icons.add_rounded),
          label: Text(
            'new_order'.tr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _orderCard(BuildContext context, DiagnosticOrder order) {
    final accent = _accent(order);
    final isCritical = order.flag == 'critical';
    return PremiumCard(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 6,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [accent, accent.withValues(alpha: 0.45)],
                ),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(Radii.card),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: isCritical
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFF8F1D12),
                                      ClinicColors.red,
                                    ],
                                  )
                                : heroGradient,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            isCritical
                                ? Icons.emergency_rounded
                                : Icons.biotech_rounded,
                            color:
                                isCritical ? Colors.white : ClinicColors.mint,
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                order.testName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                  color: ClinicColors.ink,
                                  letterSpacing: -0.2,
                                  height: 1.2,
                                ),
                              ),
                              Text(
                                order.patientName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.md),
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.sm,
                      children: [
                        _chip(order.status),
                        if (order.flag != null)
                          StatusChip(
                            label: order.flag!.toUpperCase(),
                            icon: isCritical
                                ? Icons.emergency_rounded
                                : order.flag == 'normal'
                                    ? Icons.check_circle_rounded
                                    : Icons.flag_rounded,
                            color: order.flag == 'normal'
                                ? ClinicColors.green
                                : ClinicColors.red,
                            soft: order.flag == 'normal'
                                ? ClinicColors.greenSoft
                                : ClinicColors.redSoft,
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.lg),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.md,
                        vertical: Space.md,
                      ),
                      decoration: BoxDecoration(
                        color: ClinicColors.surface.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(Radii.inner),
                      ),
                      child: PipelineStepper(
                        steps: const [
                          'Order',
                          'Collect',
                          'Process',
                          'Result',
                          'Authorize',
                        ],
                        currentIndex: switch (order.status) {
                          'ordered' => 0,
                          'collected' => 1,
                          'processing' => 2,
                          'completed' => 3,
                          'reviewed' => 4,
                          _ => 0,
                        },
                        critical: isCritical,
                      ),
                    ),
                    if (order.resultValue != null) ...[
                      const SizedBox(height: Space.md),
                      Container(
                        padding: const EdgeInsets.all(Space.lg),
                        decoration: BoxDecoration(
                          color: isCritical
                              ? ClinicColors.redSoft
                              : order.flag == 'normal'
                                  ? ClinicColors.greenSoft
                                  : ClinicColors.amberSoft,
                          borderRadius: BorderRadius.circular(Radii.inner),
                          border: Border.all(
                            color: (isCritical
                                    ? ClinicColors.red
                                    : order.flag == 'normal'
                                        ? ClinicColors.green
                                        : ClinicColors.amber)
                                .withValues(alpha: 0.30),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'result'.tr.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.3,
                                      color: isCritical
                                          ? ClinicColors.red
                                          : ClinicColors.slate,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      '${order.resultValue}'
                                      '${order.unit != null ? ' ${order.unit}' : ''}',
                                      style: TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.6,
                                        height: 1.05,
                                        color: isCritical
                                            ? ClinicColors.red
                                            : ClinicColors.ink,
                                      ),
                                    ),
                                  ),
                                  if (order.enteredBy != null)
                                    Text(
                                      'Entered by ${order.enteredBy}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                            if (order.flag != null)
                              StatusChip(
                                label: order.flag!.toUpperCase(),
                                icon: isCritical
                                    ? Icons.emergency_rounded
                                    : Icons.flag_rounded,
                                color: order.flag == 'normal'
                                    ? ClinicColors.green
                                    : ClinicColors.red,
                                soft: Colors.white.withValues(alpha: 0.85),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (_actionLabel(order.status) != null) ...[
                      const SizedBox(height: Space.lg),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: () => _advance(order),
                          icon: Icon(_actionIcon(order.status)),
                          label: Text(
                            _actionLabel(order.status)!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
