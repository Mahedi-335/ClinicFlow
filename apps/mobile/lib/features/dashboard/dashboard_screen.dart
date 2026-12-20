import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/repositories/repositories.dart';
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
    final role = shell.role.value;
    final queue = DemoClinicData.instance.entries();
    final next = queue.firstWhere(
      (entry) => entry.status == QueueStatus.called,
      orElse: () => queue.first,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: 'today'.tr, subtitle: 'demo_note'.tr),
        const SizedBox(height: Space.lg),
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'appointments'.tr,
                value: '24',
                icon: Icons.calendar_month_rounded,
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: MetricCard(
                label: 'waiting'.tr,
                value: '6',
                icon: Icons.hourglass_top_rounded,
                accent: ClinicColors.blue,
                soft: ClinicColors.blueSoft,
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'in_consultation'.tr,
                value: '3',
                icon: Icons.medical_services_rounded,
                accent: ClinicColors.amber,
                soft: ClinicColors.amberSoft,
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: MetricCard(
                label: 'completed'.tr,
                value: '15',
                icon: Icons.task_alt_rounded,
                accent: ClinicColors.green,
                soft: ClinicColors.greenSoft,
              ),
            ),
          ],
        ),
        if (role.canBilling) ...[
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: MetricCard(
                  label: 'revenue_today'.tr,
                  value: formatMoney(1845000),
                  icon: Icons.payments_rounded,
                  accent: ClinicColors.violet,
                  soft: ClinicColors.violetSoft,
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
        ],
        const SizedBox(height: Space.xl),
        PremiumCard(
          onTap: role.canQueueManage
              ? () => shell.goToTab(ShellTab.queue)
              : null,
          child: Row(
            children: [
              Container(
                width: 58,
                height: 58,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ClinicColors.amberSoft,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.confirmation_number_rounded,
                  color: ClinicColors.amber,
                  size: 28,
                ),
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${'next_token'.tr} ${next.token}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${next.practitionerName} · ${next.room}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              StatusChip.queue(next.status),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Quick actions'),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            if (role.canBook)
              ActionChip(
                avatar: const Icon(Icons.person_add_rounded, size: 18),
                label: Text('register_patient'.tr),
                onPressed: () =>
                    Get.to<void>(() => const PatientRegistrationScreen()),
              ),
            if (role.canBook)
              ActionChip(
                avatar: const Icon(Icons.event_rounded, size: 18),
                label: Text('book_appointment'.tr),
                onPressed: () => Get.to<void>(() => const BookingScreen()),
              ),
            if (role.canQueueManage)
              ActionChip(
                avatar: const Icon(Icons.campaign_rounded, size: 18),
                label: Text('call_next'.tr),
                onPressed: () => shell.goToTab(ShellTab.queue),
              ),
            ActionChip(
              avatar: const Icon(Icons.tv_rounded, size: 18),
              label: const Text('Waiting display'),
              onPressed: () => Get.to<void>(() => const WaitingDisplayScreen()),
            ),
          ],
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(
          title: 'Queue snapshot',
          subtitle: 'Live sync arrives with Phase 9 WebSocket',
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
