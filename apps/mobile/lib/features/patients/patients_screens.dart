import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/api_repositories.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Patients: aurora register hero, prominent search, rich identity cards
/// (gradient avatar, number, phone, age/sex, blood, allergy, last visit),
/// a designed duplicate dialog, and a profile hero + timeline rail.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  String _query = '';
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      return Obx(() => _body(context, role, data.patients.toList()));
    }
    return _body(context, role, DemoClinicData.instance.search(_query));
  }

  Widget _body(BuildContext context, ClinicRole role, List<Patient> patients) {
    final live = Get.find<ClinicData>().isLive;
    final data = Get.find<ClinicData>();
    final todayIds = live
        ? data.appointments.map((a) => a.patientId).toSet()
        : DemoClinicData.instance.entries().map((e) => e.patientName).toSet();
    final visible = patients.where((patient) {
      return switch (_filter) {
        'allergy' => patient.allergies.isNotEmpty,
        'today' => live
            ? todayIds.contains(patient.id)
            : todayIds.contains(patient.name),
        _ => true,
      };
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(
          title: 'patients'.tr,
          subtitle: '${patients.length} ${'on_record'.tr}',
          actionIcon: role.canBook ? Icons.add_rounded : null,
          actionTooltip: 'register_patient'.tr,
          onAction: role.canBook
              ? () => Get.to<void>(() => const PatientRegistrationScreen())
              : null,
        ),
        const SizedBox(height: Space.lg),
        SearchField(
          hint: 'search_patients'.tr,
          onChanged: (value) {
            setState(() => _query = value);
            final data = Get.find<ClinicData>();
            if (data.isLive) data.searchPatients(value);
          },
        ),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final (key, label) in [
              ('all', 'all'.tr),
              ('allergy', 'allergy'.tr),
              ('today', 'today_filter'.tr),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _filter == key,
                showCheckmark: false,
                selectedColor: ClinicColors.tealDark,
                backgroundColor: Colors.white,
                side: const BorderSide(color: ClinicColors.cardBorder),
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _filter == key ? Colors.white : ClinicColors.ink,
                ),
                onSelected: (_) => setState(() => _filter = key),
              ),
          ],
        ),
        const SizedBox(height: Space.lg),
        if (visible.isEmpty)
          StateView.empty(title: 'No patient found')
        else
          for (var i = 0; i < visible.length; i++) ...[
            AnimatedEntrance(
              delay: Duration(milliseconds: 50 * i),
              child: _PatientCard(
                patient: visible[i],
                role: role,
                // Last-visit is demo timeline data; never invent it live.
                lastVisit: live
                    ? null
                    : DemoClinicData.instance
                        .timeline(visible[i].id)
                        .first
                        .when,
                onTap: () => Get.to<void>(
                  () => PatientProfileScreen(patient: visible[i]),
                ),
              ),
            ),
            const SizedBox(height: Space.md),
          ],
      ],
    );
  }
}

class _PatientCard extends StatelessWidget {
  const _PatientCard({
    required this.patient,
    required this.role,
    required this.lastVisit,
    required this.onTap,
  });

  final Patient patient;
  final ClinicRole role;
  final String? lastVisit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${patient.name}, ${patient.patientNumber}',
      child: PremiumCard(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AvatarBadge(initials: patient.initials, size: 58),
                const SizedBox(width: Space.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        patient.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16.5,
                          color: ClinicColors.ink,
                          letterSpacing: -0.2,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _MiniChip(
                            icon: Icons.badge_rounded,
                            label: patient.patientNumber,
                            color: ClinicColors.navy,
                            soft: ClinicColors.blueSoft,
                          ),
                          _MiniChip(
                            icon: Icons.phone_rounded,
                            label: patient.phone,
                            color: ClinicColors.slate,
                            soft: ClinicColors.surface,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.sm),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: ClinicColors.tealSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.chevron_right_rounded,
                    color: ClinicColors.tealDark,
                    size: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            const Divider(),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _MiniChip(
                  icon: Icons.cake_rounded,
                  label: '${patient.ageLabel} · ${patient.sex}',
                ),
                if (role.canClinical && patient.bloodGroup != null)
                  _MiniChip(
                    icon: Icons.bloodtype_rounded,
                    label: 'Blood ${patient.bloodGroup}',
                    color: ClinicColors.red,
                    soft: ClinicColors.redSoft,
                  ),
                if (role.canClinical && patient.allergies.isNotEmpty)
                  _MiniChip(
                    icon: Icons.warning_rounded,
                    label: 'Allergy: ${patient.allergies.first}',
                    color: ClinicColors.amber,
                    soft: ClinicColors.amberSoft,
                  ),
                if (lastVisit != null)
                  _MiniChip(
                    icon: Icons.history_rounded,
                    label: 'Last visit · $lastVisit',
                    color: ClinicColors.violet,
                    soft: ClinicColors.violetSoft,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PatientRegistrationScreen extends StatefulWidget {
  const PatientRegistrationScreen({super.key});

  @override
  State<PatientRegistrationScreen> createState() =>
      _PatientRegistrationScreenState();
}

class _PatientRegistrationScreenState extends State<PatientRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String _sex = 'Female';

  @override
  void initState() {
    super.initState();
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      data.drafts.load('patient-registration').then((draft) {
        if (draft != null && mounted) {
          setState(() {
            _name.text = '${draft['name'] ?? ''}';
            _phone.text = '${draft['phone'] ?? ''}';
          });
        }
      });
    }
    void saveDraft() {
      if (data.isLive) {
        data.drafts.save('patient-registration', {
          'name': _name.text,
          'phone': _phone.text,
        });
      }
    }

    _name.addListener(saveDraft);
    _phone.addListener(saveDraft);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// One designed duplicate dialog for live and demo: candidate identity
  /// cards, the safe choice first, register-anyway clearly secondary.
  Future<bool> _confirmDuplicate(
    List<({String name, String detail, String reason})> candidates,
  ) async {
    if (!mounted) return false;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.xl,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titlePadding: const EdgeInsets.fromLTRB(
          Space.xl,
          Space.xl,
          Space.xl,
          0,
        ),
        contentPadding: const EdgeInsets.fromLTRB(
          Space.xl,
          Space.lg,
          Space.xl,
          0,
        ),
        actionsPadding: const EdgeInsets.all(Space.xl),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [ClinicColors.amber, ClinicColors.gold],
                ),
                borderRadius: BorderRadius.circular(19),
                boxShadow: [
                  BoxShadow(
                    color: ClinicColors.amber.withValues(alpha: 0.34),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.people_alt_rounded,
                color: Colors.white,
                size: 28,
              ),
            ),
            const SizedBox(height: Space.lg),
            const Text(
              'Possible duplicate patient',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: ClinicColors.ink,
                letterSpacing: -0.3,
                height: 1.25,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'A similar patient already exists. ClinicFlow never '
                'merges records automatically.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: Space.lg),
              for (final candidate in candidates) ...[
                Container(
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                    color: ClinicColors.amberSoft,
                    borderRadius: BorderRadius.circular(Radii.inner),
                    border: Border.all(
                      color: ClinicColors.amber.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AvatarBadge(
                        initials: candidate.name.isEmpty
                            ? '?'
                            : candidate.name.trim()[0].toUpperCase(),
                        size: 46,
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              candidate.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: ClinicColors.ink,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              candidate.detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 6),
                            _MiniChip(
                              icon: Icons.link_rounded,
                              label: candidate.reason,
                              color: ClinicColors.amber,
                              soft: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.sm),
              ],
            ],
          ),
        ),
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PrimaryButton(
                label: 'Use existing patient',
                icon: Icons.how_to_reg_rounded,
                onPressed: () => Navigator.pop(context, false),
              ),
              const SizedBox(height: Space.sm),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ClinicColors.amber,
                    side: BorderSide(
                      color: ClinicColors.amber.withValues(alpha: 0.55),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.person_add_rounded, size: 19),
                  label: const Text(
                    'Register anyway',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return proceed == true;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      try {
        Patient patient;
        try {
          patient = await data.repositories.registerPatient(
            fullName: _name.text,
            phone: _phone.text,
            sex: _sex.toLowerCase(),
            facilityId: data.facilityId,
          );
        } on ApiException catch (e) {
          if (!e.isDuplicatePatient) rethrow;
          final confirmed = await _confirmDuplicate([
            for (final c in e.candidates)
              (
                name: '${c['fullName'] ?? c['name'] ?? 'Patient'}',
                detail: '${c['patientNumber'] ?? ''} · ${c['phone'] ?? ''}',
                reason: (c['reasons'] as List?)?.join(', ') ?? 'possible match',
              ),
          ]);
          if (!confirmed) return;
          patient = await data.repositories.registerPatient(
            fullName: _name.text,
            phone: _phone.text,
            sex: _sex.toLowerCase(),
            confirmDuplicate: true,
            facilityId: data.facilityId,
          );
        }
        await data.drafts.clear('patient-registration');
        await data.searchPatients('');
        if (!mounted) return;
        Get.back<void>();
        showClinicSnack(
          'Patient registered: ${patient.patientNumber} · ${patient.name}',
        );
      } on ApiException catch (e) {
        showClinicSnack(e.message);
      }
      return;
    }
    // Demo duplicate rule mirrors backend: same phone warns, never merges.
    final duplicate = DemoClinicData.instance
        .search(_phone.text.trim())
        .where(
          (p) =>
              p.phone.replaceAll('-', '') ==
              _phone.text.trim().replaceAll('-', ''),
        )
        .toList();
    if (duplicate.isNotEmpty && mounted) {
      final proceed = await _confirmDuplicate([
        for (final candidate in duplicate)
          (
            name: candidate.name,
            detail: '${candidate.patientNumber} · ${candidate.phone}',
            reason: 'same phone number',
          ),
      ]);
      if (!proceed) return;
    }
    if (!mounted) return;
    Get.back<void>();
    showClinicSnack('Patient registered (demo) with a new patient number.');
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'register_patient'.tr,
      subtitle: 'Duplicate check runs before saving',
      children: [
        Container(
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [ClinicColors.tealSoft, ClinicColors.mintSoft],
            ),
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(
              color: ClinicColors.teal.withValues(alpha: 0.28),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: tealGradient,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.shield_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'One record per patient',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'We check name and phone first, so the same person '
                      'never gets two patient numbers.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(title: 'Identity'),
              const SizedBox(height: Space.md),
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                      validator: (value) =>
                          (value == null || value.trim().length < 3)
                              ? 'Enter the patient name'
                              : null,
                    ),
                    const SizedBox(height: Space.lg),
                    const TextField(
                      decoration: InputDecoration(
                        labelText: 'Date of birth / age',
                        hintText: 'e.g. 12 Mar 1990 or 34 years',
                        prefixIcon: Icon(Icons.cake_rounded),
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    Text(
                      'Sex',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: ClinicColors.ink,
                          ),
                    ),
                    const SizedBox(height: Space.sm),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final sex in ['Female', 'Male', 'Other']) ...[
                            Expanded(
                              child: _SexTile(
                                label: sex,
                                selected: _sex == sex,
                                onTap: () => setState(() => _sex = sex),
                              ),
                            ),
                            if (sex != 'Other') const SizedBox(width: Space.sm),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.xl),
              const SectionHeader(title: 'Contact & safety'),
              const SizedBox(height: Space.md),
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Mobile number',
                        hintText: '01712-345678',
                        prefixIcon: Icon(Icons.phone_rounded),
                      ),
                      validator: (value) =>
                          (value == null || value.trim().length < 10)
                              ? 'Enter a valid mobile number'
                              : null,
                    ),
                    const SizedBox(height: Space.lg),
                    const TextField(
                      decoration: InputDecoration(
                        labelText: 'Emergency contact',
                        prefixIcon: Icon(Icons.emergency_rounded),
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    const TextField(
                      decoration: InputDecoration(
                        labelText: 'National ID (optional)',
                        prefixIcon: Icon(Icons.badge_rounded),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.xl),
              PrimaryButton(
                label: 'register_patient'.tr,
                icon: Icons.how_to_reg_rounded,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SexTile extends StatelessWidget {
  const _SexTile({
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
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.inner),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 52),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: Space.sm,
              vertical: Space.md,
            ),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              color: selected ? null : Colors.white,
              borderRadius: BorderRadius.circular(Radii.inner),
              border: Border.all(
                color: selected ? Colors.transparent : ClinicColors.cardBorder,
              ),
              boxShadow: selected ? softShadow(0.16) : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 16,
                  color: selected ? ClinicColors.mint : ClinicColors.slate,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: selected ? Colors.white : ClinicColors.ink,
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

/// Patient profile: identity, clinical summary (role permitting),
/// documents, and a timeline. Live mode builds the timeline and the
/// document list from the API; demo mode uses labelled demo data.
/// One thing, one place: documents live only here on the profile.
class PatientProfileScreen extends StatefulWidget {
  const PatientProfileScreen({super.key, required this.patient});

  final Patient patient;

  @override
  State<PatientProfileScreen> createState() => _PatientProfileScreenState();
}

class _PatientProfileScreenState extends State<PatientProfileScreen> {
  bool _loading = false;
  bool _uploading = false;
  List<TimelineEvent> _timeline = const [];
  bool _timelinePartial = false;
  List<PatientDocument> _documents = const [];

  /// null = loaded, 'locked' = 403 for this role, 'error' = retryable.
  String? _documentsState;

  PatientNotificationPreferences? _preferences;
  String? _preferencesState;
  String? _savingChannel;

  Patient get patient => widget.patient;
  ClinicData get _data => Get.find<ClinicData>();
  bool get _live => _data.isLive;

  @override
  void initState() {
    super.initState();
    if (_live) {
      _load();
    } else {
      _timeline = DemoClinicData.instance.timeline(patient.id);
      _documents = DemoClinicData.instance.documents(patient.id);
      _preferences =
          DemoClinicData.instance.demoNotificationPreferences(patient.id);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repos = _data.repositories;
    // Timeline and documents load independently; one failing must not
    // blank the other.
    final timelineFuture = repos.patientTimeline(patient);
    final preferencesFuture = _loadPreferences();
    List<PatientDocument> documents = const [];
    String? documentsState;
    try {
      documents = await repos.patientDocuments(patient.id);
    } on ApiException catch (e) {
      documentsState = e.statusCode == 403 ? 'locked' : 'error';
    } catch (_) {
      documentsState = 'error';
    }
    final timeline = await timelineFuture;
    await preferencesFuture;
    if (!mounted) return;
    setState(() {
      _loading = false;
      _timeline = timeline.events;
      _timelinePartial = timeline.isPartial;
      _documents = documents;
      _documentsState = documentsState;
    });
  }

  /// Notification preferences load on their own: a failure here
  /// must not blank the timeline or documents.
  Future<void> _loadPreferences() async {
    try {
      final preferences =
          await _data.repositories.notificationPreferences(patient.id);
      if (!mounted) return;
      setState(() {
        _preferences = preferences;
        _preferencesState = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(
        () => _preferencesState = e.statusCode == 403 ? 'locked' : 'error',
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _preferencesState = 'error');
    }
  }

  /// Backend PUT needs patients.update (or reports.read); without it
  /// the toggles are read-only instead of failing on tap.
  bool get _canEditPreferences {
    if (!_live) return true;
    final session = _data.session;
    if (session.user == null) return true;
    return session.canAny(['patients.update', 'reports.read']);
  }

  Future<void> _toggleChannel(String channel, bool enabled) async {
    final current = _preferences;
    if (current == null || _savingChannel != null) return;
    if (!_live) {
      DemoClinicData.instance.setDemoNotificationPreference(
        patient.id,
        channel: channel,
        optedOut: !enabled,
      );
      setState(() => _preferences = current.withChannel(channel, enabled));
      showClinicSnack('demo_preference_saved'.tr);
      return;
    }
    setState(() => _savingChannel = channel);
    try {
      await _data.repositories.setNotificationPreference(
        patient.id,
        channel: channel,
        optedOut: !enabled,
      );
      if (!mounted) return;
      setState(() => _preferences = current.withChannel(channel, enabled));
      showClinicSnack('preference_saved'.tr);
    } on ApiException catch (e) {
      // Toggle stays as it was; the backend did not accept the change.
      showClinicSnack(e.message);
    } catch (_) {
      showClinicSnack('could_not_load_preferences'.tr);
    } finally {
      if (mounted) setState(() => _savingChannel = null);
    }
  }

  bool get _canUpload {
    if (!_live) return true;
    final session = _data.session;
    // Unknown session (should not happen live): let the API decide.
    if (session.user == null) return true;
    return session.canAny(['patients.update', 'encounters.create']);
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    if (picked == null || !mounted) return;
    final mimeType = mimeTypeForFileName(picked.name);
    if (mimeType == null) {
      showClinicSnack('document_not_allowed'.tr);
      return;
    }
    final knownSize = picked.lengthSync();
    if (knownSize != null && knownSize > maxPatientDocumentBytes) {
      showClinicSnack('document_too_large'.tr);
      return;
    }
    final documentType = await _chooseDocumentType();
    if (documentType == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final bytes = await picked.readAsBytes();
      if (bytes.length > maxPatientDocumentBytes) {
        showClinicSnack('document_too_large'.tr);
        return;
      }
      if (_live) {
        await _data.repositories.uploadPatientDocument(
          patient.id,
          fileName: picked.name,
          mimeType: mimeType,
          base64: base64Encode(bytes),
          documentType: documentType,
          facilityId: _data.facilityId,
        );
        if (!mounted) return;
        showClinicSnack('document_uploaded'.tr);
        await _load();
      } else {
        DemoClinicData.instance.addDemoDocument(
          patientId: patient.id,
          fileName: picked.name,
          mimeType: mimeType,
          sizeBytes: bytes.length,
          documentType: documentType,
        );
        if (!mounted) return;
        setState(() {
          _documents = DemoClinicData.instance.documents(patient.id);
        });
        showClinicSnack('demo_document'.tr);
      }
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } catch (_) {
      showClinicSnack('open_failed'.tr);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<String?> _chooseDocumentType() {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.sm,
                  Space.page,
                  Space.sm,
                ),
                child: Text(
                  'choose_document_type'.tr,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ClinicColors.ink,
                  ),
                ),
              ),
              for (final type in patientDocumentTypes)
                ListTile(
                  dense: true,
                  leading: const Icon(
                    Icons.description_outlined,
                    color: ClinicColors.tealDark,
                  ),
                  title: Text(documentTypeLabel(type)),
                  onTap: () => Navigator.pop(context, type),
                ),
              const SizedBox(height: Space.sm),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDocument(PatientDocument document) async {
    if (document.isDemo || !_live) {
      showClinicSnack('demo_document'.tr);
      return;
    }
    try {
      final link = await _data.repositories
          .patientDocumentDownloadUrl(patient.id, document.id);
      final uri = Uri.tryParse(link.url);
      final opened = uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        // No viewer/browser handled it: offer the signed link itself.
        await Clipboard.setData(ClipboardData(text: link.url));
        showClinicSnack('link_copied'.tr);
      }
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } catch (_) {
      showClinicSnack('open_failed'.tr);
    }
  }

  IconData _iconFor(String kind) => switch (kind) {
        'encounter' || 'history' => Icons.medical_services_outlined,
        'prescription' => Icons.medication_outlined,
        'result' => Icons.biotech_outlined,
        'invoice' => Icons.receipt_long_outlined,
        'document' => Icons.folder_outlined,
        'allergy' => Icons.warning_amber_rounded,
        'condition' => Icons.monitor_heart_outlined,
        'registration' => Icons.how_to_reg_outlined,
        _ => Icons.calendar_month_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    return ClinicPage(
      title: patient.name,
      subtitle:
          '${patient.patientNumber} · ${patient.ageLabel} · ${patient.sex}',
      children: [
        _ProfileHero(patient: patient),
        const SizedBox(height: Space.xl),
        if (role.canClinical) ...[
          const SectionHeader(title: 'Clinical summary'),
          const SizedBox(height: Space.md),
          if (patient.allergies.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(
                color: ClinicColors.redSoft,
                borderRadius: BorderRadius.circular(Radii.card),
                border: Border.all(
                  color: ClinicColors.red.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_rounded,
                    color: ClinicColors.red,
                    size: 22,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'ALLERGY ALERT',
                          style: TextStyle(
                            color: ClinicColors.red,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          patient.allergies.join(', '),
                          style: const TextStyle(
                            color: ClinicColors.red,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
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
          EqualMetricRow(
            left: MetricCard(
              label: 'Blood group',
              value: patient.bloodGroup ?? '—',
              icon: Icons.bloodtype_rounded,
              accent: ClinicColors.red,
              soft: ClinicColors.redSoft,
            ),
            right: MetricCard(
              label: 'Long-term conditions',
              value: '${patient.conditions.length}',
              icon: Icons.monitor_heart_rounded,
              accent: ClinicColors.violet,
              soft: ClinicColors.violetSoft,
            ),
          ),
          const SizedBox(height: Space.md),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient.conditions.isEmpty
                      ? 'No long-term condition recorded.'
                      : 'Conditions',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ClinicColors.ink,
                  ),
                ),
                if (patient.conditions.isNotEmpty) ...[
                  const SizedBox(height: Space.md),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final condition in patient.conditions)
                        _MiniChip(
                          icon: Icons.monitor_heart_rounded,
                          label: condition,
                          color: ClinicColors.violet,
                          soft: ClinicColors.violetSoft,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ] else ...[
          StateView.permission(),
        ],
        const SizedBox(height: Space.xl),
        // Notification preferences live on the patient profile only
        // (one thing, one place).
        SectionHeader(
          title: 'notification_preferences'.tr,
          subtitle: _live
              ? 'notification_preferences_sub'.tr
              : 'demo_notification_preferences_sub'.tr,
        ),
        const SizedBox(height: Space.md),
        _preferencesBody(),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'documents'.tr,
          subtitle: 'documents_sub'.tr,
          actionLabel: _canUpload && _documentsState != 'locked'
              ? (_uploading ? 'uploading'.tr : 'upload'.tr)
              : null,
          onAction: _uploading ? null : _upload,
        ),
        const SizedBox(height: Space.md),
        _documentsBody(),
        const SizedBox(height: Space.xl),
        SectionHeader(title: 'timeline'.tr),
        const SizedBox(height: Space.md),
        _timelineBody(),
      ],
    );
  }

  Widget _preferencesBody() {
    if (_preferencesState == 'locked') {
      return _SimpleNote(
        icon: Icons.lock_outline_rounded,
        text: 'preferences_locked'.tr,
      );
    }
    if (_preferencesState == 'error') {
      return _SimpleNote(
        icon: Icons.cloud_off_outlined,
        text: 'could_not_load_preferences'.tr,
        actionLabel: 'retry'.tr,
        onAction: _loadPreferences,
      );
    }
    final preferences = _preferences;
    if (preferences == null) return const _SimpleLoading();
    final editable = _canEditPreferences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Column(
            children: [
              for (var i = 0; i < patientNotificationChannels.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 68),
                _ChannelRow(
                  channel: patientNotificationChannels[i],
                  enabled:
                      preferences.isEnabled(patientNotificationChannels[i]),
                  saving: _savingChannel == patientNotificationChannels[i],
                  onChanged: editable
                      ? (value) => _toggleChannel(
                            patientNotificationChannels[i],
                            value,
                          )
                      : null,
                ),
              ],
            ],
          ),
        ),
        if (!editable) ...[
          const SizedBox(height: Space.md),
          _SimpleNote(
            icon: Icons.lock_outline_rounded,
            text: 'preferences_read_only'.tr,
          ),
        ],
      ],
    );
  }

  Widget _documentsBody() {
    if (_loading) return const _SimpleLoading();
    if (_documentsState == 'locked') {
      return _SimpleNote(
        icon: Icons.lock_outline_rounded,
        text: 'documents_locked'.tr,
      );
    }
    if (_documentsState == 'error') {
      return _SimpleNote(
        icon: Icons.cloud_off_outlined,
        text: 'could_not_load_documents'.tr,
        actionLabel: 'retry'.tr,
        onAction: _load,
      );
    }
    if (_documents.isEmpty) {
      return _SimpleNote(
        icon: Icons.folder_outlined,
        text: '${'no_documents'.tr}\n${'no_documents_sub'.tr}',
      );
    }
    return PremiumCard(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Column(
        children: [
          for (var i = 0; i < _documents.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 68),
            _DocumentRow(
              document: _documents[i],
              onTap: () => _openDocument(_documents[i]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _timelineBody() {
    if (_loading) return const _SimpleLoading();
    if (_timeline.isEmpty) {
      return _SimpleNote(
        icon: Icons.history_rounded,
        text: 'no_timeline'.tr,
        actionLabel: _timelinePartial ? 'retry'.tr : null,
        onAction: _timelinePartial ? _load : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.lg,
            Space.lg,
            Space.sm,
          ),
          child: Column(
            children: [
              for (var i = 0; i < _timeline.length; i++)
                _TimelineRow(
                  event: _timeline[i],
                  icon: _iconFor(_timeline[i].kind),
                  isLast: i == _timeline.length - 1,
                ),
            ],
          ),
        ),
        if (_timelinePartial) ...[
          const SizedBox(height: Space.md),
          _SimpleNote(
            icon: Icons.info_outline_rounded,
            text: 'timeline_partial'.tr,
            actionLabel: 'retry'.tr,
            onAction: _load,
          ),
        ],
      ],
    );
  }
}

/// One channel toggle row: icon, name, on/off state, switch.
class _ChannelRow extends StatelessWidget {
  const _ChannelRow({
    required this.channel,
    required this.enabled,
    required this.saving,
    required this.onChanged,
  });

  final String channel;
  final bool enabled;
  final bool saving;
  final ValueChanged<bool>? onChanged;

  IconData get _icon => switch (channel) {
        'sms' => Icons.sms_outlined,
        'email' => Icons.mail_outline_rounded,
        'push' => Icons.notifications_outlined,
        _ => Icons.phone_android_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final label = 'channel_$channel'.tr;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.sm,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: enabled ? ClinicColors.tealSoft : ClinicColors.surface,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                _icon,
                size: 20,
                color: enabled ? ClinicColors.tealDark : ClinicColors.slate,
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ClinicColors.ink,
                    ),
                  ),
                  Text(
                    enabled ? 'channel_on'.tr : 'channel_off'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            if (saving)
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            else
              Switch(
                value: enabled,
                onChanged: onChanged,
                activeThumbColor: ClinicColors.tealDark,
              ),
          ],
        ),
      ),
    );
  }
}

class _SimpleLoading extends StatelessWidget {
  const _SimpleLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: Space.xl),
      child: Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      ),
    );
  }
}

class _SimpleNote extends StatelessWidget {
  const _SimpleNote({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: ClinicColors.slate, size: 22),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: ClinicColors.slate,
                    height: 1.4,
                  ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({required this.document, required this.onTap});

  final PatientDocument document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final date = dateLabel(document.createdAt);
    return Semantics(
      button: true,
      label: document.title,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.lg,
            vertical: Space.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: ClinicColors.tealSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  document.isPdf
                      ? Icons.picture_as_pdf_outlined
                      : Icons.image_outlined,
                  color: ClinicColors.tealDark,
                  size: 20,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: ClinicColors.ink,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        document.typeLabel,
                        if (date.isNotEmpty) date,
                        document.sizeLabel,
                        if (document.isDemo) 'demo_data'.tr,
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              const Icon(
                Icons.open_in_new_rounded,
                size: 18,
                color: ClinicColors.slate,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.patient});

  final Patient patient;

  @override
  Widget build(BuildContext context) {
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AvatarBadge(initials: patient.initials, size: 56),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              patient.name,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: ClinicColors.ink,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _GlassChip(
                                  icon: Icons.badge_rounded,
                                  label: patient.patientNumber,
                                ),
                                _GlassChip(
                                  icon: Icons.cake_rounded,
                                  label: '${patient.ageLabel} · ${patient.sex}',
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.lg,
                      vertical: Space.sm,
                    ),
                    decoration: BoxDecoration(
                      color: ClinicColors.tealSoft.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(Radii.inner),
                      border: Border.all(color: ClinicColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.phone_rounded,
                          color: ClinicColors.mint,
                          size: 20,
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Text(
                            patient.phone,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ClinicColors.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (patient.emergencyContact != null) ...[
                    const SizedBox(height: Space.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.emergency_rounded,
                          size: 18,
                          color: ClinicColors.gold,
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: Text(
                            'Emergency: ${patient.emergencyContact}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ClinicColors.slate,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: ClinicColors.tealSoft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: ClinicColors.tealDark),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ClinicColors.ink,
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

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.event,
    required this.icon,
    required this.isLast,
  });

  final TimelineEvent event;
  final IconData icon;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 38,
            child: Column(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: ClinicColors.tealSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: ClinicColors.tealDark, size: 19),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: ClinicColors.cardBorder,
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
                children: [
                  Text(
                    event.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      color: ClinicColors.ink,
                      height: 1.3,
                    ),
                  ),
                  if (event.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      event.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (event.when.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      event.when,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: ClinicColors.slate,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({
    required this.icon,
    required this.label,
    this.color = ClinicColors.tealDark,
    this.soft = ClinicColors.tealSoft,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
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
