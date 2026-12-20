import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/repositories/repositories.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

class AppointmentsScreen extends StatefulWidget {
  const AppointmentsScreen({super.key});

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> {
  late List<Appointment> _items = DemoClinicData.instance.today();
  int _dayOffset = 0;

  String get _dayLabel => switch (_dayOffset) {
    -1 => 'Yesterday',
    0 => 'Today',
    1 => 'Tomorrow',
    _ => 'In $_dayOffset days',
  };

  void _update(Appointment item, AppointmentStatus status, String message) {
    setState(() {
      _items = [
        for (final a in _items)
          if (a.id == item.id) a.copyWith(status: status) else a,
      ];
    });
    showClinicSnack(message);
  }

  Future<void> _reschedule(Appointment item) async {
    final slots = DemoClinicData.instance.availableSlots();
    final picked = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(
                title: 'Reschedule appointment',
                subtitle: 'Only free slots are shown; conflicts are rejected',
              ),
              const SizedBox(height: Space.lg),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final slot in slots)
                    ActionChip(
                      label: Text(slot),
                      onPressed: () => Navigator.pop(context, slot),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _items = [
        for (final a in _items)
          if (a.id == item.id)
            a.copyWith(status: AppointmentStatus.confirmed, timeLabel: picked)
          else
            a,
      ];
    });
    showClinicSnack('Rescheduled to $picked. History saved (demo).');
  }

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'appointments'.tr,
          subtitle: '$_dayLabel · Dr. Farhana Rahman · Room 3',
        ),
        const SizedBox(height: Space.lg),
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'Previous day',
              onPressed: () => setState(() => _dayOffset--),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: PremiumCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.md,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.calendar_month_rounded,
                      color: ClinicColors.tealDark,
                    ),
                    const SizedBox(width: Space.sm),
                    Flexible(
                      child: Text(
                        _dayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            IconButton.filledTonal(
              tooltip: 'Next day',
              onPressed: () => setState(() => _dayOffset++),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        if (_dayOffset != 0)
          StateView.empty(title: 'No appointments $_dayLabel'.toLowerCase())
        else
          for (final item in _items) ...[
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: ClinicColors.blueSoft,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Text(
                          item.timeLabel,
                          style: const TextStyle(
                            color: ClinicColors.blue,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.patientName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: ClinicColors.ink,
                              ),
                            ),
                            Text(
                              '${item.patientNumber} · ${item.reasonCategory}'
                              '${item.token != null ? ' · Token ${item.token}' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      StatusChip.appointment(item.status),
                    ],
                  ),
                  if (role.canBook &&
                      item.status != AppointmentStatus.completed &&
                      item.status != AppointmentStatus.cancelled &&
                      item.status != AppointmentStatus.noShow) ...[
                    const SizedBox(height: Space.lg),
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.sm,
                      children: [
                        if (item.status == AppointmentStatus.requested)
                          FilledButton.tonalIcon(
                            onPressed: () => _update(
                              item,
                              AppointmentStatus.confirmed,
                              'Appointment confirmed (demo).',
                            ),
                            icon: const Icon(Icons.event_available_rounded),
                            label: Text('confirm'.tr),
                          ),
                        if (item.status == AppointmentStatus.confirmed)
                          FilledButton.tonalIcon(
                            onPressed: () => _update(
                              item,
                              AppointmentStatus.checkedIn,
                              'Checked in. Queue token created (demo).',
                            ),
                            icon: const Icon(Icons.how_to_reg_rounded),
                            label: Text('check_in'.tr),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => _reschedule(item),
                          icon: const Icon(Icons.schedule_rounded),
                          label: const Text('Reschedule'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _update(
                            item,
                            AppointmentStatus.cancelled,
                            'Appointment cancelled with history (demo).',
                          ),
                          icon: const Icon(Icons.cancel_rounded),
                          label: Text('cancel'.tr),
                        ),
                        if (item.status == AppointmentStatus.confirmed)
                          OutlinedButton.icon(
                            onPressed: () => _update(
                              item,
                              AppointmentStatus.noShow,
                              'Marked no-show (demo).',
                            ),
                            icon: const Icon(Icons.person_off_rounded),
                            label: Text('no_show'.tr),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Space.md),
          ],
        if (role.canBook) ...[
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: 'book_appointment'.tr,
                  icon: Icons.event_rounded,
                  onPressed: () => Get.to<void>(() => const BookingScreen()),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      Get.to<void>(() => const BookingScreen(walkIn: true)),
                  icon: const Icon(Icons.directions_walk_rounded),
                  label: Text('walk_in'.tr),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class BookingScreen extends StatefulWidget {
  const BookingScreen({super.key, this.walkIn = false});

  final bool walkIn;

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  String? _slot;
  String _patient = 'আয়েশা সিদ্দিকা খাতুন';

  @override
  Widget build(BuildContext context) {
    final slots = DemoClinicData.instance.availableSlots();
    return ClinicPage(
      title: widget.walkIn ? 'walk_in'.tr : 'book_appointment'.tr,
      subtitle: widget.walkIn
          ? 'Register, check in and get a token in one step'
          : 'Free slots only · conflicts are rejected by the server',
      children: [
        const SectionHeader(title: 'Patient'),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final patient in DemoClinicData.instance.search(''))
              ChoiceChip(
                label: Text(
                  patient.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: _patient == patient.name,
                onSelected: (_) => setState(() => _patient = patient.name),
              ),
          ],
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(
          title: 'Doctor & room',
          subtitle: 'Dr. Farhana Rahman · Medicine · Room 3 · ৳800.00',
        ),
        const SizedBox(height: Space.xl),
        if (!widget.walkIn) ...[
          const SectionHeader(title: 'Available slots'),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final slot in slots)
                ChoiceChip(
                  label: Text(slot),
                  selected: _slot == slot,
                  onSelected: (_) => setState(() => _slot = slot),
                ),
            ],
          ),
          const SizedBox(height: Space.xl),
        ],
        const TextField(
          decoration: InputDecoration(
            labelText: 'Reason category',
            hintText: 'General consultation',
            prefixIcon: Icon(Icons.notes_rounded),
          ),
        ),
        const SizedBox(height: Space.xl),
        PrimaryButton(
          label: widget.walkIn ? 'Check in & get token' : 'Confirm booking',
          icon: Icons.task_alt_rounded,
          onPressed: (!widget.walkIn && _slot == null)
              ? null
              : () {
                  Get.back<void>();
                  showClinicSnack(
                    widget.walkIn
                        ? 'Walk-in checked in. Token A-018 (demo).'
                        : 'Booked for $_slot. Reminder scheduled (demo).',
                  );
                },
        ),
        if (!widget.walkIn && _slot == null) ...[
          const SizedBox(height: Space.md),
          Text(
            'Select a slot to continue.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
