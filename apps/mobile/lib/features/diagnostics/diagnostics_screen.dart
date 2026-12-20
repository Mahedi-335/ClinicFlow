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
        'reviewed' => const StatusChip(
            label: 'Reviewed',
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'diagnostics'.tr,
          subtitle: 'Order → specimen → result → authorization',
        ),
        const SizedBox(height: Space.lg),
        Container(
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            color: ClinicColors.blueSoft,
            borderRadius: BorderRadius.circular(Radii.inner),
          ),
          child: const Row(
            children: [
              Icon(Icons.info_rounded, color: ClinicColors.blue),
              SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'The person who enters a result cannot authorize it. '
                  'Critical results notify the ordering doctor.',
                  style: TextStyle(
                    color: ClinicColors.blue,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        for (final order in _orders) ...[
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: ClinicColors.violetSoft,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.biotech_rounded,
                        color: ClinicColors.violet,
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.testName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: ClinicColors.ink,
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
                    _chip(order.status),
                  ],
                ),
                const SizedBox(height: Space.lg),
                PipelineStepper(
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
                  critical: order.flag == 'critical',
                ),
                if (order.resultValue != null) ...[
                  const SizedBox(height: Space.lg),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Result: ${order.resultValue}'
                          '${order.unit != null ? ' ${order.unit}' : ''}'
                          '${order.enteredBy != null ? ' · entered by ${order.enteredBy}' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (order.flag != null)
                        StatusChip(
                          label: order.flag!.toUpperCase(),
                          icon: order.flag == 'critical'
                              ? Icons.emergency_rounded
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
                ],
                if (_actionLabel(order.status) != null) ...[
                  const SizedBox(height: Space.lg),
                  FilledButton.tonalIcon(
                    onPressed: () => _advance(order),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(_actionLabel(order.status)!),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        OutlinedButton.icon(
          onPressed: () => showClinicSnack(
            Get.find<ClinicData>().isLive
                ? 'Order tests from the doctor workspace encounter.'
                : 'New diagnostic order form connects in Phase 9.',
          ),
          icon: const Icon(Icons.add_rounded),
          label: const Text('New diagnostic order'),
        ),
      ],
    );
  }
}
