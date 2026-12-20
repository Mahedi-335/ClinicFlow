import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/api_repositories.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Appointments: aurora date-strip hero, a time-rail timeline where each
/// card has exactly one primary action (the rest stay quiet), a premium
/// slot grid, and a walk-in path that looks nothing like booking.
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

  Future<void> _update(
    Appointment item,
    AppointmentStatus status,
    String message,
  ) async {
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      final action = switch (status) {
        AppointmentStatus.confirmed => 'confirm',
        AppointmentStatus.checkedIn => 'check-in',
        AppointmentStatus.cancelled => 'cancel',
        AppointmentStatus.noShow => 'no-show',
        _ => null,
      };
      if (action == null) return;
      try {
        if (action == 'confirm') {
          // Reminder timing comes from More > Settings (one place).
          await data.ensureReminderPresetLoaded();
          await data.repositories.confirmAppointment(
            item.id,
            reminderOffsetsMinutes: data.reminderPreset.value.offsetsMinutes,
          );
        } else {
          await data.repositories.appointmentAction(
            item.id,
            action,
            action == 'cancel' ? {'reason': 'Cancelled from app'} : null,
          );
        }
        await data.refreshAppointments();
        await data.refreshQueue();
        showClinicSnack(message.replaceAll(' (demo)', ''));
      } on ApiException catch (e) {
        if (e.isNetwork && action == 'check-in') {
          await data.enqueuePending({
            'kind': 'check-in',
            'appointmentId': item.id,
          });
          showClinicSnack(
            'Offline: check-in queued and will sync automatically.',
          );
        } else {
          showClinicSnack(e.message);
        }
      }
      return;
    }
    setState(() {
      _items = [
        for (final a in _items)
          if (a.id == item.id) a.copyWith(status: status) else a,
      ];
    });
    showClinicSnack(message);
  }

  Future<void> _reschedule(Appointment item) async {
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      try {
        final slots = await data.repositories.slots(
          practitionerId: item.practitionerId,
          facilityId: item.facilityId.isNotEmpty
              ? item.facilityId
              : (data.facilityId ?? ''),
          date: DateTime.now().add(Duration(days: _dayOffset)),
        );
        if (!mounted) return;
        if (slots.isEmpty) {
          showClinicSnack('No free slots for this doctor on this day.');
          return;
        }
        final picked = await _showSlotSheet<SlotOption>(
          context,
          patientName: item.patientName,
          slots: [for (final slot in slots) (label: slot.label, value: slot)],
        );
        if (picked == null) return;
        await data.ensureReminderPresetLoaded();
        await data.repositories.reschedule(
          item.id,
          startsAt: picked.startsAt,
          endsAt: picked.endsAt,
          reminderOffsetsMinutes: data.reminderPreset.value.offsetsMinutes,
        );
        await data.refreshAppointments();
        showClinicSnack('Rescheduled to ${picked.label}. History saved.');
      } on ApiException catch (e) {
        showClinicSnack(e.message);
      }
      return;
    }
    final slots = DemoClinicData.instance.availableSlots();
    final picked = await _showSlotSheet<String>(
      context,
      patientName: item.patientName,
      slots: [for (final slot in slots) (label: slot, value: slot)],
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
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      return Obx(() {
        _items = data.appointments.toList();
        return _body(context, role);
      });
    }
    return _body(context, role);
  }

  Widget _body(BuildContext context, ClinicRole role) {
    final live = Get.find<ClinicData>().isLive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(
          title: 'appointments'.tr,
          actionIcon: role.canBook ? Icons.add_rounded : null,
          actionTooltip: 'book_appointment'.tr,
          onAction: role.canBook
              ? () => Get.to<void>(() => const BookingScreen())
              : null,
          subtitle: live
              ? '$_dayLabel · live appointments'
              : '$_dayLabel · Dr. Farhana Rahman · Room 3',
        ),
        const SizedBox(height: Space.lg),
        AnimatedEntrance(
          child: _DateHero(
            dayOffset: _dayOffset,
            dayLabel: _dayLabel,
            total: _dayOffset == 0 ? _items.length : 0,
            checkedIn: _dayOffset == 0
                ? _items
                    .where(
                      (a) =>
                          a.status == AppointmentStatus.checkedIn ||
                          a.status == AppointmentStatus.inProgress,
                    )
                    .length
                : 0,
            awaiting: _dayOffset == 0
                ? _items
                    .where((a) => a.status == AppointmentStatus.requested)
                    .length
                : 0,
            onSelect: (offset) => setState(() => _dayOffset = offset),
          ),
        ),
        const SizedBox(height: Space.lg),
        if (_dayOffset != 0)
          StateView.empty(title: 'No appointments $_dayLabel'.toLowerCase())
        else if (_items.isEmpty)
          StateView.empty(title: 'No appointments today')
        else
          for (var i = 0; i < _items.length; i++)
            AnimatedEntrance(
              delay: Duration(milliseconds: 45 * i),
              child: _TimelineAppointment(
                item: _items[i],
                isLast: i == _items.length - 1,
                actions: role.canBook &&
                        _items[i].status != AppointmentStatus.completed &&
                        _items[i].status != AppointmentStatus.cancelled &&
                        _items[i].status != AppointmentStatus.noShow
                    ? _actionsFor(_items[i])
                    : null,
              ),
            ),
        if (role.canBook) ...[
          const SizedBox(height: Space.lg),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 3,
                  child: PrimaryButton(
                    label: 'book_appointment'.tr,
                    icon: Icons.event_rounded,
                    onPressed: () => Get.to<void>(() => const BookingScreen()),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  flex: 2,
                  child: _WalkInButton(
                    onTap: () =>
                        Get.to<void>(() => const BookingScreen(walkIn: true)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// One primary action per card; everything else is a quiet text action.
  Widget _actionsFor(Appointment item) {
    final quiet = <Widget>[
      _QuietAction(
        icon: Icons.schedule_rounded,
        label: 'Reschedule',
        onTap: () => _reschedule(item),
      ),
      _QuietAction(
        icon: Icons.cancel_rounded,
        label: 'cancel'.tr,
        color: ClinicColors.red,
        onTap: () => _update(
          item,
          AppointmentStatus.cancelled,
          'Appointment cancelled with history (demo).',
        ),
      ),
      if (item.status == AppointmentStatus.confirmed)
        _QuietAction(
          icon: Icons.person_off_rounded,
          label: 'no_show'.tr,
          onTap: () =>
              _update(item, AppointmentStatus.noShow, 'Marked no-show (demo).'),
        ),
    ];
    final primary = switch (item.status) {
      AppointmentStatus.requested => (
          icon: Icons.event_available_rounded,
          label: 'confirm'.tr,
          onTap: () => _update(
                item,
                AppointmentStatus.confirmed,
                'Appointment confirmed (demo).',
              ),
        ),
      AppointmentStatus.confirmed => (
          icon: Icons.how_to_reg_rounded,
          label: 'check_in'.tr,
          onTap: () => _update(
                item,
                AppointmentStatus.checkedIn,
                'Checked in. Queue token created (demo).',
              ),
        ),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (primary != null) ...[
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ClinicColors.tealDark,
                foregroundColor: Colors.white,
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
          const SizedBox(height: Space.sm),
        ],
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: quiet),
      ],
    );
  }
}

/// Aurora hero: selected day, day counts, and the date strip in one panel.
class _DateHero extends StatelessWidget {
  const _DateHero({
    required this.dayOffset,
    required this.dayLabel,
    required this.total,
    required this.checkedIn,
    required this.awaiting,
    required this.onSelect,
  });

  final int dayOffset;
  final String dayLabel;
  final int total;
  final int checkedIn;
  final int awaiting;
  final ValueChanged<int> onSelect;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final selectedDate = DateTime.now().add(Duration(days: dayOffset));
    // Strip grows with the user's text size instead of clipping at 1.6x.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final stripHeight = 92 + 34 * (scale - 1).clamp(0.0, 1.0);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: ClinicColors.cardBorder),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.08),
            blurRadius: 28,
            offset: const Offset(0, 15),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Stack(
          children: [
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
                            Text(
                              dayLabel.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ClinicColors.slate,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '${selectedDate.day} ${_months[selectedDate.month - 1]}',
                                style: const TextStyle(
                                  color: ClinicColors.ink,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8,
                                  height: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      _HeroCount(value: '$total', label: 'booked'),
                      const SizedBox(width: Space.sm),
                      _HeroCount(value: '$checkedIn', label: 'arrived'),
                      const SizedBox(width: Space.sm),
                      _HeroCount(
                        value: '$awaiting',
                        label: 'to confirm',
                        amber: awaiting > 0,
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  SizedBox(
                    height: stripHeight,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: 7,
                      separatorBuilder: (_, __) =>
                          const SizedBox(width: Space.sm),
                      itemBuilder: (context, i) {
                        final offset = i - 1;
                        final date = DateTime.now().add(Duration(days: offset));
                        final selected = offset == dayOffset;
                        return Semantics(
                          button: true,
                          selected: selected,
                          label: offset == 0
                              ? 'Today'
                              : '${_weekdays[date.weekday - 1]} ${date.day}',
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => onSelect(offset),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: 60,
                                padding: const EdgeInsets.symmetric(
                                  vertical: Space.md,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  gradient: selected
                                      ? const LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            ClinicColors.teal,
                                            ClinicColors.tealDark,
                                          ],
                                        )
                                      : null,
                                  color: selected
                                      ? null
                                      : ClinicColors.tealSoft.withValues(
                                          alpha: 0.5,
                                        ),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: selected
                                        ? Colors.transparent
                                        : ClinicColors.cardBorder,
                                  ),
                                  boxShadow: selected
                                      ? [
                                          BoxShadow(
                                            color: ClinicColors.mint.withValues(
                                              alpha: 0.35,
                                            ),
                                            blurRadius: 16,
                                            offset: const Offset(0, 8),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      offset == 0
                                          ? 'Today'
                                          : _weekdays[date.weekday - 1],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: selected
                                            ? Colors.white
                                            : ClinicColors.slate,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '${date.day}',
                                        style: TextStyle(
                                          fontSize: 21,
                                          fontWeight: FontWeight.w800,
                                          height: 1,
                                          color: selected
                                              ? Colors.white
                                              : ClinicColors.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: selected
                                            ? Colors.white
                                            : ClinicColors.cardBorder,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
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
      width: 64,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.sm,
        vertical: Space.md,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: amber ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(
          color: amber
              ? ClinicColors.gold.withValues(alpha: 0.6)
              : ClinicColors.cardBorder,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: amber ? ClinicColors.gold : Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ClinicColors.slate,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Time rail + card: the day reads top-to-bottom like a clinic board.
class _TimelineAppointment extends StatelessWidget {
  const _TimelineAppointment({
    required this.item,
    required this.isLast,
    required this.actions,
  });

  final Appointment item;
  final bool isLast;
  final Widget? actions;

  List<Color> get _nodeGradient => switch (item.status) {
        AppointmentStatus.inProgress => const [
            ClinicColors.amber,
            ClinicColors.gold,
          ],
        AppointmentStatus.checkedIn => const [
            ClinicColors.tealDark,
            ClinicColors.mint,
          ],
        AppointmentStatus.confirmed => const [
            ClinicColors.blue,
            ClinicColors.sky,
          ],
        AppointmentStatus.requested => const [
            ClinicColors.violet,
            ClinicColors.blue,
          ],
        AppointmentStatus.completed => const [
            ClinicColors.green,
            ClinicColors.mint,
          ],
        AppointmentStatus.cancelled || AppointmentStatus.noShow => const [
            ClinicColors.red,
            ClinicColors.amber,
          ],
      };

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 58,
            child: Column(
              children: [
                Container(
                  width: 58,
                  constraints: const BoxConstraints(minHeight: 58),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: Space.sm,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _nodeGradient,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: _nodeGradient.first.withValues(alpha: 0.30),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Text(
                    item.timeLabel,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                      height: 1.2,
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
              padding: EdgeInsets.only(bottom: isLast ? 0 : Space.md),
              child: PremiumCard(
                padding: const EdgeInsets.all(Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      item.patientName,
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
                      '${item.patientNumber} · ${item.reasonCategory}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: Space.md),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        StatusChip.appointment(item.status),
                        if (item.token != null)
                          _MetaChip(
                            icon: Icons.confirmation_number_rounded,
                            label: 'Token ${item.token}',
                            color: ClinicColors.amber,
                            soft: ClinicColors.amberSoft,
                          ),
                        _MetaChip(
                          icon: Icons.meeting_room_rounded,
                          label: item.room,
                          color: ClinicColors.slate,
                          soft: ClinicColors.surface,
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
            ),
          ),
        ],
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

/// Walk-in is a different job from booking, so it never looks like it:
/// warm amber, walking figure, "token now" promise.
class _WalkInButton extends StatelessWidget {
  const _WalkInButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'walk_in'.tr,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.inner + 2),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.sm,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [ClinicColors.amber, ClinicColors.gold],
              ),
              borderRadius: BorderRadius.circular(Radii.inner + 2),
              boxShadow: [
                BoxShadow(
                  color: ClinicColors.amber.withValues(alpha: 0.34),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.directions_walk_rounded,
                  color: Colors.white,
                  size: 21,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'walk_in'.tr,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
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

/// Shared premium reschedule sheet (live and demo look identical).
Future<T?> _showSlotSheet<T>(
  BuildContext context, {
  required String patientName,
  required List<({String label, T value})> slots,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.xl,
          Space.md,
          Space.xl,
          Space.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: ClinicColors.cardBorder,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
              ),
            ),
            const SizedBox(height: Space.lg),
            SectionHeader(
              title: 'Reschedule appointment',
              subtitle:
                  '$patientName · only free slots are shown; conflicts are rejected',
            ),
            const SizedBox(height: Space.lg),
            _SlotGrid(
              labels: [for (final slot in slots) slot.label],
              selectedLabel: null,
              onPick: (index) => Navigator.pop(context, slots[index].value),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Equal three-column slot grid; tiles grow with text size, never clip.
class _SlotGrid extends StatelessWidget {
  const _SlotGrid({
    required this.labels,
    required this.selectedLabel,
    required this.onPick,
  });

  final List<String> labels;
  final String? selectedLabel;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final chipWidth = (constraints.maxWidth - Space.md * 2) / 3;
        return Wrap(
          spacing: Space.md,
          runSpacing: Space.md,
          children: [
            for (var i = 0; i < labels.length; i++)
              SizedBox(
                width: chipWidth,
                child: _SlotChip(
                  label: labels[i],
                  selected: labels[i] == selectedLabel,
                  onTap: () => onPick(i),
                ),
              ),
          ],
        );
      },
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
  String? _patientId;
  String? _practitionerId;
  SlotOption? _slotOption;
  List<SlotOption> _liveSlots = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      _patientId = data.patients.isEmpty ? null : data.patients.first.id;
      _practitionerId =
          data.practitioners.isEmpty ? null : data.practitioners.first.id;
      _loadSlots();
    }
  }

  Future<void> _loadSlots() async {
    final data = Get.find<ClinicData>();
    if (_practitionerId == null || data.facilityId == null) return;
    try {
      final slots = await data.repositories.slots(
        practitionerId: _practitionerId!,
        facilityId: data.facilityId!,
        date: DateTime.now(),
      );
      if (mounted) setState(() => _liveSlots = slots);
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    }
  }

  Future<void> _submitLive() async {
    final data = Get.find<ClinicData>();
    if (_patientId == null ||
        _practitionerId == null ||
        data.facilityId == null) {
      showClinicSnack('Register a patient and set up a practitioner first.');
      return;
    }
    setState(() => _busy = true);
    try {
      if (widget.walkIn) {
        final result = await data.repositories.walkIn(
          patientId: _patientId!,
          practitionerId: _practitionerId!,
          facilityId: data.facilityId!,
        );
        final token = result['tokenNumber'] ??
            (result['queueEntry'] as Map?)?['tokenNumber'];
        await data.refreshAppointments();
        await data.refreshQueue();
        Get.back<void>();
        showClinicSnack(
          'Walk-in checked in${token != null ? '. Token T-$token' : ''}.',
        );
      } else {
        if (_slotOption == null) return;
        await data.ensureReminderPresetLoaded();
        final offsets = data.reminderPreset.value.offsetsMinutes;
        await data.repositories.bookAppointment(
          patientId: _patientId!,
          practitionerId: _practitionerId!,
          facilityId: data.facilityId!,
          startsAt: _slotOption!.startsAt,
          endsAt: _slotOption!.endsAt,
          reminderOffsetsMinutes: offsets,
        );
        await data.refreshAppointments();
        Get.back<void>();
        showClinicSnack(
          offsets.isEmpty
              ? 'Booked for ${_slotOption!.label}. No reminder set.'
              : 'Booked for ${_slotOption!.label}. Reminder scheduled.',
        );
      }
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final slots = DemoClinicData.instance.availableSlots();
    final live = Get.find<ClinicData>().isLive;
    final patients = live
        ? Get.find<ClinicData>().patients
        : DemoClinicData.instance.search('');
    return ClinicPage(
      title: widget.walkIn ? 'walk_in'.tr : 'book_appointment'.tr,
      subtitle: widget.walkIn
          ? 'Register, check in and get a token in one step'
          : 'Free slots only · conflicts are rejected by the server',
      children: [
        if (widget.walkIn) ...[
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [ClinicColors.amberSoft, ClinicColors.goldSoft],
              ),
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(
                color: ClinicColors.amber.withValues(alpha: 0.38),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [ClinicColors.amber, ClinicColors.gold],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: ClinicColors.amber.withValues(alpha: 0.34),
                        blurRadius: 14,
                        offset: const Offset(0, 7),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.directions_walk_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'No slot needed — token now',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: ClinicColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'The patient joins today\'s queue straight away '
                        'and gets the next token.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.xl),
        ],
        const SectionHeader(title: 'Patient'),
        const SizedBox(height: Space.md),
        if (patients.isEmpty)
          StateView.empty(title: 'No patient found')
        else
          for (final patient in patients) ...[
            _SelectCard(
              initials: patient.initials,
              title: patient.name,
              subtitle: '${patient.patientNumber} · ${patient.phone}',
              selected:
                  live ? _patientId == patient.id : _patient == patient.name,
              onTap: () => setState(() {
                _patient = patient.name;
                _patientId = patient.id;
              }),
            ),
            const SizedBox(height: Space.sm),
          ],
        const SizedBox(height: Space.lg),
        if (live) ...[
          const SectionHeader(title: 'Doctor'),
          const SizedBox(height: Space.md),
          for (final practitioner in Get.find<ClinicData>().practitioners) ...[
            _SelectCard(
              initials: practitioner.name.isEmpty
                  ? '?'
                  : practitioner.name.trim()[0].toUpperCase(),
              title: practitioner.name,
              subtitle: 'Tap to see free slots',
              selected: _practitionerId == practitioner.id,
              onTap: () {
                setState(() {
                  _practitionerId = practitioner.id;
                  _slotOption = null;
                  _slot = null;
                });
                _loadSlots();
              },
            ),
            const SizedBox(height: Space.sm),
          ],
        ] else ...[
          const SectionHeader(title: 'Doctor & room'),
          const SizedBox(height: Space.md),
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              gradient: heroGradient,
              borderRadius: BorderRadius.circular(Radii.card),
              boxShadow: softShadow(0.18),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.card),
              child: Stack(
                children: [
                  const Positioned.fill(child: PulseMotif(opacity: 0.7)),
                  Row(
                    children: [
                      const AvatarBadge(initials: 'FR', size: 54),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Dr. Farhana Rahman',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Medicine · Room 3',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.84),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(Radii.pill),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.30),
                          ),
                        ),
                        child: const Text(
                          '৳800.00',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        if (!widget.walkIn) ...[
          SectionHeader(
            title: 'Available slots',
            subtitle: _slot == null
                ? 'Only free slots are shown'
                : 'Selected: $_slot',
          ),
          const SizedBox(height: Space.md),
          if (live && _liveSlots.isEmpty)
            StateView.empty(title: 'No free slots today')
          else
            _SlotGrid(
              labels:
                  live ? [for (final slot in _liveSlots) slot.label] : slots,
              selectedLabel: _slot,
              onPick: (index) => setState(() {
                if (live) {
                  _slotOption = _liveSlots[index];
                  _slot = _liveSlots[index].label;
                } else {
                  _slot = slots[index];
                }
              }),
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
          onPressed: _busy || (!widget.walkIn && _slot == null)
              ? null
              : () {
                  if (Get.find<ClinicData>().isLive) {
                    _submitLive();
                  } else {
                    Get.back<void>();
                    showClinicSnack(
                      widget.walkIn
                          ? 'Walk-in checked in. Token A-018 (demo).'
                          : 'Booked for $_slot. Reminder scheduled (demo).',
                    );
                  }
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

/// Selectable identity card — long Bangla/English names wrap, never clip
/// inside a chip.
class _SelectCard extends StatelessWidget {
  const _SelectCard({
    required this.initials,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String initials;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [ClinicColors.tealSoft, ClinicColors.mintSoft],
                    )
                  : null,
              color: selected ? null : Colors.white,
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(
                color: selected ? ClinicColors.teal : ClinicColors.cardBorder,
                width: selected ? 1.6 : 1,
              ),
              boxShadow: softShadow(selected ? 0.10 : 0.04),
            ),
            child: Row(
              children: [
                AvatarBadge(initials: initials, size: 48),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          color: ClinicColors.ink,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.sm),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: selected ? ClinicColors.tealDark : ClinicColors.slate,
                  size: 24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Slot $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.inner),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 56),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: Space.md,
            ),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              color: selected ? null : Colors.white,
              borderRadius: BorderRadius.circular(Radii.inner),
              border: Border.all(
                color: selected ? Colors.transparent : ClinicColors.cardBorder,
              ),
              boxShadow: selected ? softShadow(0.18) : softShadow(0.03),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.schedule_rounded,
                  size: 17,
                  color: selected ? ClinicColors.mint : ClinicColors.tealDark,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    height: 1.2,
                    color: selected ? Colors.white : ClinicColors.ink,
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
