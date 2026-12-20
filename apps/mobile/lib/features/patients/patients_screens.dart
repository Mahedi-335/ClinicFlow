import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  String _query = '';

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'patients'.tr,
          subtitle: 'Search by name, phone, patient number or ID',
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
        const SizedBox(height: Space.lg),
        if (patients.isEmpty)
          StateView.empty(title: 'No patient found')
        else
          for (final patient in patients) ...[
            PremiumCard(
              onTap: () =>
                  Get.to<void>(() => PatientProfileScreen(patient: patient)),
              child: Row(
                children: [
                  AvatarBadge(initials: patient.initials),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          patient.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ClinicColors.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${patient.patientNumber} · ${patient.phone}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 6),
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
                                label: patient.bloodGroup!,
                                color: ClinicColors.red,
                                soft: ClinicColors.redSoft,
                              ),
                            if (role.canClinical &&
                                patient.allergies.isNotEmpty)
                              const _MiniChip(
                                icon: Icons.warning_rounded,
                                label: 'Allergy',
                                color: ClinicColors.amber,
                                soft: ClinicColors.amberSoft,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: ClinicColors.slate,
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.md),
          ],
        if (role.canBook) ...[
          const SizedBox(height: Space.sm),
          PrimaryButton(
            label: 'register_patient'.tr,
            icon: Icons.person_add_rounded,
            onPressed: () =>
                Get.to<void>(() => const PatientRegistrationScreen()),
          ),
        ],
      ],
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

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      Future<bool> confirmDuplicate(
        List<Map<String, dynamic>> candidates,
      ) async {
        if (!mounted) return false;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Possible duplicate patient'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'A similar patient already exists. ClinicFlow never '
                  'merges records automatically.',
                ),
                const SizedBox(height: Space.lg),
                for (final c in candidates)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${c['fullName'] ?? c['name'] ?? 'Patient'}'),
                    subtitle: Text(
                      '${c['patientNumber'] ?? ''} · ${c['phone'] ?? ''} · ${(c['reasons'] as List?)?.join(', ') ?? 'possible match'}',
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Use existing patient'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Register anyway'),
              ),
            ],
          ),
        );
        return proceed == true;
      }

      try {
        Patient patient;
        try {
          patient = await data.repositories.registerPatient(
            fullName: _name.text,
            phone: _phone.text,
            sex: _sex.toLowerCase(),
          );
        } on ApiException catch (e) {
          if (!e.isDuplicatePatient) rethrow;
          if (!await confirmDuplicate(e.candidates)) return;
          patient = await data.repositories.registerPatient(
            fullName: _name.text,
            phone: _phone.text,
            sex: _sex.toLowerCase(),
            confirmDuplicate: true,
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
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.card),
          ),
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: ClinicColors.amber,
            size: 36,
          ),
          title: const Text('Possible duplicate patient'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A patient with this phone number already exists. '
                'ClinicFlow never merges records automatically.',
              ),
              const SizedBox(height: Space.lg),
              for (final candidate in duplicate)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: AvatarBadge(initials: candidate.initials, size: 42),
                  title: Text(
                    candidate.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${candidate.patientNumber} · ${candidate.phone} · same phone',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Use existing patient'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Register anyway'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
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
        Form(
          key: _formKey,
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
                validator: (value) => (value == null || value.trim().length < 3)
                    ? 'Enter the patient name'
                    : null,
              ),
              const SizedBox(height: Space.lg),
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
                  labelText: 'Date of birth / age',
                  hintText: 'e.g. 12 Mar 1990 or 34 years',
                  prefixIcon: Icon(Icons.cake_rounded),
                ),
              ),
              const SizedBox(height: Space.lg),
              Wrap(
                spacing: Space.sm,
                children: [
                  for (final sex in ['Female', 'Male', 'Other'])
                    ChoiceChip(
                      label: Text(sex),
                      selected: _sex == sex,
                      onSelected: (_) => setState(() => _sex = sex),
                    ),
                ],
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

class PatientProfileScreen extends StatelessWidget {
  const PatientProfileScreen({super.key, required this.patient});

  final Patient patient;

  IconData _iconFor(String kind) => switch (kind) {
        'encounter' => Icons.medical_services_rounded,
        'prescription' => Icons.medication_rounded,
        'result' => Icons.biotech_rounded,
        'invoice' => Icons.receipt_long_rounded,
        'document' => Icons.folder_rounded,
        _ => Icons.calendar_month_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    final timeline = DemoClinicData.instance.timeline(patient.id);
    return ClinicPage(
      title: patient.name,
      subtitle:
          '${patient.patientNumber} · ${patient.ageLabel} · ${patient.sex}',
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AvatarBadge(initials: patient.initials, size: 56),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          patient.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          patient.phone,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Call patient',
                    onPressed: () =>
                        showClinicSnack('Calling is wired in Phase 9.'),
                    icon: const Icon(
                      Icons.call_rounded,
                      color: ClinicColors.tealDark,
                    ),
                  ),
                ],
              ),
              if (patient.emergencyContact != null) ...[
                const SizedBox(height: Space.lg),
                Row(
                  children: [
                    const Icon(
                      Icons.emergency_rounded,
                      size: 18,
                      color: ClinicColors.amber,
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        'Emergency: ${patient.emergencyContact}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        if (role.canClinical) ...[
          const SectionHeader(title: 'Clinical summary'),
          const SizedBox(height: Space.md),
          if (patient.allergies.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(
                color: ClinicColors.redSoft,
                borderRadius: BorderRadius.circular(Radii.inner),
                border: Border.all(
                  color: ClinicColors.red.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_rounded, color: ClinicColors.red),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      'Allergy: ${patient.allergies.join(', ')}',
                      style: const TextStyle(
                        color: ClinicColors.red,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: Space.md),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Blood group: ${patient.bloodGroup ?? '—'}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: Space.sm),
                Text(
                  patient.conditions.isEmpty
                      ? 'No long-term condition recorded.'
                      : 'Conditions: ${patient.conditions.join(', ')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ] else ...[
          StateView.permission(),
        ],
        const SizedBox(height: Space.xl),
        const SectionHeader(
          title: 'Timeline',
          subtitle: 'Appointments, visits, prescriptions and billing',
        ),
        const SizedBox(height: Space.md),
        PremiumCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < timeline.length; i++) ...[
                ListTile(
                  leading: Column(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              ClinicColors.tealSoft,
                              ClinicColors.mintSoft,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: ClinicColors.teal.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Icon(
                          _iconFor(timeline[i].kind),
                          color: ClinicColors.tealDark,
                          size: 20,
                        ),
                      ),
                      if (i < timeline.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            margin: const EdgeInsets.only(top: 4),
                            color: ClinicColors.cardBorder,
                          ),
                        ),
                    ],
                  ),
                  title: Text(
                    timeline[i].title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${timeline[i].subtitle}\n${timeline[i].when}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                ),
                if (i < timeline.length - 1) const Divider(indent: 72),
              ],
            ],
          ),
        ),
      ],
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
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
