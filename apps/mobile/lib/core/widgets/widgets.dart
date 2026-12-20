import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../models/models.dart';

/// Premium shield + pulse brand mark, drawn so it stays crisp at any size.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 52, this.onDark = true});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'ClinicFlow logo',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: onDark
              ? LinearGradient(
                  colors: [
                    Colors.white.withValues(alpha: 0.20),
                    Colors.white.withValues(alpha: 0.08),
                  ],
                )
              : clinicGradient,
          borderRadius: BorderRadius.circular(size * 0.32),
          border: Border.all(
            color: onDark
                ? Colors.white.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
        child: Icon(
          Icons.monitor_heart_rounded,
          color: Colors.white,
          size: size * 0.56,
        ),
      ),
    );
  }
}

class GradientHeader extends StatelessWidget {
  const GradientHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.child,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 0),
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        gradient: clinicGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: softShadow(0.16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandMark(size: 46),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.84),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: Space.sm),
                trailing!,
              ],
            ],
          ),
          if (child != null) ...[const SizedBox(height: Space.lg), child!],
        ],
      ),
    );
  }
}

class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.30)),
      ),
      child: Text(
        'demo_data'.tr.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

class PremiumCard extends StatelessWidget {
  const PremiumCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(Space.lg),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: ClinicColors.cardBorder),
        boxShadow: softShadow(),
      ),
      child: onTap == null
          ? content
          : Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(Radii.card),
                child: content,
              ),
            ),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.accent = ClinicColors.teal,
    this.soft = ClinicColors.tealSoft,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value',
      child: PremiumCard(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: accent, size: 21),
            ),
            const SizedBox(height: Space.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: ClinicColors.slate, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Status is never colour alone: every chip carries icon + text.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.soft,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color soft;

  factory StatusChip.appointment(AppointmentStatus status) {
    return switch (status) {
      AppointmentStatus.requested => StatusChip(
        label: 'requested'.tr,
        icon: Icons.schedule_rounded,
        color: ClinicColors.violet,
        soft: ClinicColors.violetSoft,
      ),
      AppointmentStatus.confirmed => StatusChip(
        label: 'confirmed'.tr,
        icon: Icons.event_available_rounded,
        color: ClinicColors.blue,
        soft: ClinicColors.blueSoft,
      ),
      AppointmentStatus.checkedIn => StatusChip(
        label: 'checked_in'.tr,
        icon: Icons.how_to_reg_rounded,
        color: ClinicColors.tealDark,
        soft: ClinicColors.tealSoft,
      ),
      AppointmentStatus.inProgress => StatusChip(
        label: 'in_progress'.tr,
        icon: Icons.medical_services_rounded,
        color: ClinicColors.amber,
        soft: ClinicColors.amberSoft,
      ),
      AppointmentStatus.completed => StatusChip(
        label: 'completed'.tr,
        icon: Icons.task_alt_rounded,
        color: ClinicColors.green,
        soft: ClinicColors.greenSoft,
      ),
      AppointmentStatus.cancelled => StatusChip(
        label: 'cancelled'.tr,
        icon: Icons.cancel_rounded,
        color: ClinicColors.red,
        soft: ClinicColors.redSoft,
      ),
      AppointmentStatus.noShow => StatusChip(
        label: 'no_show'.tr,
        icon: Icons.person_off_rounded,
        color: ClinicColors.red,
        soft: ClinicColors.redSoft,
      ),
    };
  }

  factory StatusChip.queue(QueueStatus status) {
    return switch (status) {
      QueueStatus.waiting => StatusChip(
        label: 'waiting'.tr,
        icon: Icons.hourglass_top_rounded,
        color: ClinicColors.blue,
        soft: ClinicColors.blueSoft,
      ),
      QueueStatus.called => StatusChip(
        label: 'called'.tr,
        icon: Icons.campaign_rounded,
        color: ClinicColors.amber,
        soft: ClinicColors.amberSoft,
      ),
      QueueStatus.serving => StatusChip(
        label: 'serving'.tr,
        icon: Icons.medical_services_rounded,
        color: ClinicColors.tealDark,
        soft: ClinicColors.tealSoft,
      ),
      QueueStatus.skipped => StatusChip(
        label: 'skipped'.tr,
        icon: Icons.skip_next_rounded,
        color: ClinicColors.violet,
        soft: ClinicColors.violetSoft,
      ),
      QueueStatus.completed => StatusChip(
        label: 'completed'.tr,
        icon: Icons.task_alt_rounded,
        color: ClinicColors.green,
        soft: ClinicColors.greenSoft,
      ),
      QueueStatus.cancelled => StatusChip(
        label: 'cancelled'.tr,
        icon: Icons.cancel_rounded,
        color: ClinicColors.red,
        soft: ClinicColors.redSoft,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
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
    );
  }
}

class AvatarBadge extends StatelessWidget {
  const AvatarBadge({super.key, required this.initials, this.size = 48});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [ClinicColors.navySoft, ClinicColors.teal],
        ),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.34,
        ),
      ),
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.controller,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search_rounded, color: ClinicColors.slate),
      ),
    );
  }
}

/// Shared empty / loading / error / permission / offline states so no
/// screen ever shows a blank or basic fallback.
class StateView extends StatelessWidget {
  const StateView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  factory StateView.empty({String title = 'Nothing here yet'}) => StateView(
    icon: Icons.inbox_rounded,
    title: title,
    message: 'New items will appear here as soon as they are added.',
  );

  factory StateView.error({VoidCallback? onRetry}) => StateView(
    icon: Icons.cloud_off_rounded,
    title: 'Could not load',
    message: 'Check the connection and try again. Nothing was lost.',
    actionLabel: 'retry'.tr,
    onAction: onRetry,
  );

  factory StateView.permission() => const StateView(
    icon: Icons.lock_rounded,
    title: 'Not available for your role',
    message:
        'This section is restricted to protect patient privacy. Ask an administrator if you need access.',
  );

  factory StateView.offline() => StateView(
    icon: Icons.wifi_off_rounded,
    title: 'offline'.tr,
    message: 'Changes will sync when the connection returns.',
  );

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: ClinicColors.tealSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(icon, color: ClinicColors.tealDark, size: 30),
          ),
          const SizedBox(height: Space.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: Space.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: Space.lg),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label = 'Loading…'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: ClinicColors.teal),
          const SizedBox(height: Space.lg),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ClinicColors.amberSoft,
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(color: ClinicColors.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            color: ClinicColors.amber,
            size: 19,
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              'offline'.tr,
              style: const TextStyle(
                color: ClinicColors.amber,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 19),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

void showClinicSnack(String message) {
  Get.snackbar(
    'ClinicFlow',
    message,
    snackPosition: SnackPosition.BOTTOM,
    margin: const EdgeInsets.all(Space.lg),
    backgroundColor: ClinicColors.navy,
    colorText: Colors.white,
    duration: const Duration(seconds: 3),
  );
}

/// Page scaffold for pushed screens: gradient mini-header + scroll body.
class ClinicPage extends StatelessWidget {
  const ClinicPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.floatingActionButton,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: Space.xxl),
          children: [
            GradientHeader(
              title: title,
              subtitle: subtitle,
              trailing: IconButton(
                tooltip: 'Back',
                onPressed: () => Get.back<void>(),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.xl,
                Space.page,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
