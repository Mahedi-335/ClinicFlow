import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/share/share_copy_buttons.dart';
import '../../core/share/share_text.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

class DoctorWorkspaceScreen extends StatefulWidget {
  const DoctorWorkspaceScreen({super.key});

  @override
  State<DoctorWorkspaceScreen> createState() => _DoctorWorkspaceScreenState();
}

class _DoctorWorkspaceScreenState extends State<DoctorWorkspaceScreen> {
  final _weight = TextEditingController(text: '72');
  final _height = TextEditingController(text: '168');
  final _complaint = TextEditingController();
  final _symptoms = TextEditingController();
  final _examination = TextEditingController();
  final _assessment = TextEditingController();
  final _carePlan = TextEditingController();
  final _systolic = TextEditingController();
  final _diastolic = TextEditingController();
  final _pulse = TextEditingController();
  final _spo2 = TextEditingController();
  bool _signed = false;
  bool _amended = false;
  String? _encounterId;
  int _noteVersion = 1;
  bool _busy = false;

  ClinicData get _data => Get.find<ClinicData>();

  QueueEntry? get _serving {
    final serving =
        _data.queue.where((e) => e.status == QueueStatus.serving).toList();
    if (serving.isNotEmpty) return serving.first;
    final called =
        _data.queue.where((e) => e.status == QueueStatus.called).toList();
    return called.isEmpty ? null : called.first;
  }

  Patient? get _livePatient {
    final entry = _serving;
    if (entry == null) {
      return _data.patients.isEmpty ? null : _data.patients.first;
    }
    for (final patient in _data.patients) {
      if (patient.id == entry.patientId || patient.name == entry.patientName) {
        return patient;
      }
    }
    return Patient(
      id: entry.patientId,
      patientNumber: '',
      name: entry.patientName,
      phone: '',
      ageLabel: '',
      sex: '',
    );
  }

  Map<String, dynamic> get _noteContent => {
        if (_complaint.text.trim().isNotEmpty)
          'chiefComplaint': _complaint.text.trim(),
        if (_symptoms.text.trim().isNotEmpty)
          'historyOfPresentIllness': _symptoms.text.trim(),
        if (_examination.text.trim().isNotEmpty)
          'examination': _examination.text.trim(),
        if (_assessment.text.trim().isNotEmpty)
          'assessment': _assessment.text.trim(),
        if (_carePlan.text.trim().isNotEmpty) 'carePlan': _carePlan.text.trim(),
      };

  void _saveLocalDraft() {
    if (_data.isLive) {
      _data.drafts.save('clinical-note', {
        'encounterId': _encounterId,
        'content': _noteContent,
      });
    }
  }

  Future<String?> _ensureEncounter() async {
    if (_encounterId != null) return _encounterId;
    final entry = _serving;
    if (entry == null) {
      showClinicSnack(
        'Call a patient from the queue first, then start consultation.',
      );
      return null;
    }
    try {
      final encounter = await _data.repositories.startEncounter(
        queueEntryId: entry.id,
        chiefComplaint:
            _complaint.text.trim().isEmpty ? null : _complaint.text.trim(),
      );
      _encounterId = '${encounter['id'] ?? ''}';
      final note = encounter['note'];
      if (note is Map && note['version'] is num) {
        _noteVersion = (note['version'] as num).toInt();
      }
      await _data.refreshQueue();
      await _data.refreshAppointments();
      if (mounted) setState(() {});
      showClinicSnack('Consultation started for ${entry.patientName}.');
      return _encounterId;
    } on ApiException catch (e) {
      showClinicSnack(e.message);
      return null;
    }
  }

  Future<void> _saveVitals() async {
    final encounterId = await _ensureEncounter();
    if (encounterId == null) return;
    final vitals = <String, dynamic>{
      if (int.tryParse(_systolic.text) != null)
        'systolicBp': int.parse(_systolic.text),
      if (int.tryParse(_diastolic.text) != null)
        'diastolicBp': int.parse(_diastolic.text),
      if (int.tryParse(_pulse.text) != null) 'pulseBpm': int.parse(_pulse.text),
      if (double.tryParse(_spo2.text) != null)
        'spo2Percent': double.parse(_spo2.text),
      if (double.tryParse(_weight.text) != null)
        'weightKg': double.parse(_weight.text),
      if (double.tryParse(_height.text) != null)
        'heightCm': double.parse(_height.text),
    };
    if (vitals.isEmpty) {
      showClinicSnack('Enter at least one vital sign.');
      return;
    }
    try {
      await _data.repositories.recordVitals(encounterId, vitals);
      showClinicSnack('Vital signs recorded.');
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    }
  }

  Future<void> _signNote() async {
    if (!_data.isLive) {
      setState(() => _signed = true);
      showClinicSnack('Note signed and locked (demo).');
      return;
    }
    final encounterId = await _ensureEncounter();
    if (encounterId == null) return;
    setState(() => _busy = true);
    try {
      final draft = await _data.repositories.saveNoteDraft(
        encounterId,
        version: _noteVersion,
        content: _noteContent,
      );
      if (draft['version'] is num) {
        _noteVersion = (draft['version'] as num).toInt();
      }
      await _data.repositories.signNote(encounterId);
      await _data.drafts.clear('clinical-note');
      if (mounted) setState(() => _signed = true);
      showClinicSnack('Note signed and locked.');
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _amendNote() async {
    if (!_data.isLive || _encounterId == null) {
      setState(() => _amended = true);
      showClinicSnack('Amendment created. Signed original preserved (demo).');
      return;
    }
    try {
      await _data.repositories.amendNote(
        _encounterId!,
        reason: 'Correction from doctor workspace',
        content: _noteContent,
      );
      if (mounted) setState(() => _amended = true);
      showClinicSnack('Amendment created. Signed original preserved.');
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    }
  }

  @override
  void dispose() {
    _weight.dispose();
    _height.dispose();
    _complaint.dispose();
    _symptoms.dispose();
    _examination.dispose();
    _assessment.dispose();
    _carePlan.dispose();
    _systolic.dispose();
    _diastolic.dispose();
    _pulse.dispose();
    _spo2.dispose();
    super.dispose();
  }

  double? get _bmi {
    final weight = double.tryParse(_weight.text);
    final heightCm = double.tryParse(_height.text);
    if (weight == null || heightCm == null || heightCm <= 0) return null;
    final heightM = heightCm / 100;
    return weight / (heightM * heightM);
  }

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    final shell = Get.find<ShellController>();
    if (_data.isLive) {
      if (!shell.canAny(['encounters.read', 'encounters.create'])) {
        return StateView.permission();
      }
      return Obx(() => _body(context, role));
    }
    if (!role.canClinical) return StateView.permission();
    return _body(context, role);
  }

  Widget _body(BuildContext context, ClinicRole role) {
    final patient =
        _data.isLive ? _livePatient : DemoClinicData.instance.search('').first;
    if (patient == null) {
      return StateView.empty(title: 'No patient in consultation');
    }
    final bmi = _bmi;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final tokenLine = _data.isLive
        ? (_serving == null
            ? 'Waiting for next patient'
            : 'Token ${_serving!.token} · ${_serving!.room} · ${_encounterId == null ? 'ready to start' : 'encounter in progress'}')
        : 'Token A-014 · Room 3 · encounter in progress';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(title: 'consult'.tr, subtitle: tokenLine),
        const SizedBox(height: Space.lg),
        _PatientHero(
          patient: patient,
          tokenLine: tokenLine,
          inProgress: !_data.isLive || _encounterId != null,
        ),
        if (patient.allergies.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          _AllergyBanner(
            text:
                '${'allergy'.tr}: ${patient.allergies.join(', ')} — check before prescribing',
          ),
        ],
        const SizedBox(height: Space.xl),
        _NoteSection(
          index: '01',
          title: 'chief_complaint'.tr,
          icon: Icons.record_voice_over_rounded,
          children: [
            TextField(
              controller: _complaint,
              onChanged: (_) => _saveLocalDraft(),
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Chief complaint',
                hintText: 'Weakness and frequent urination for 2 weeks',
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _symptoms,
              onChanged: (_) => _saveLocalDraft(),
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Symptoms & history',
                hintText: 'What the patient reports, in their words',
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        _NoteSection(
          index: '02',
          title: 'vital_signs'.tr,
          subtitle: 'Nurse or doctor can record; BMI is calculated',
          icon: Icons.monitor_heart_rounded,
          children: [
            _VitalPair(
              largeText: largeText,
              left: _VitalField(
                icon: Icons.favorite_rounded,
                accent: ClinicColors.red,
                soft: ClinicColors.redSoft,
                controller: _systolic,
                label: 'BP systolic',
                hint: '128',
                suffix: 'mmHg',
              ),
              right: _VitalField(
                icon: Icons.favorite_border_rounded,
                accent: ClinicColors.red,
                soft: ClinicColors.redSoft,
                controller: _diastolic,
                label: 'BP diastolic',
                hint: '82',
                suffix: 'mmHg',
              ),
            ),
            const SizedBox(height: Space.md),
            _VitalPair(
              largeText: largeText,
              left: _VitalField(
                icon: Icons.monitor_heart_rounded,
                accent: ClinicColors.violet,
                soft: ClinicColors.violetSoft,
                controller: _pulse,
                label: 'Pulse',
                hint: '78',
                suffix: '/min',
              ),
              right: _VitalField(
                icon: Icons.air_rounded,
                accent: ClinicColors.blue,
                soft: ClinicColors.blueSoft,
                controller: _spo2,
                label: 'SpO₂',
                hint: '98',
                suffix: '%',
              ),
            ),
            const SizedBox(height: Space.md),
            _VitalPair(
              largeText: largeText,
              left: _VitalField(
                icon: Icons.scale_rounded,
                accent: ClinicColors.tealDark,
                soft: ClinicColors.tealSoft,
                controller: _weight,
                label: 'Weight',
                suffix: 'kg',
                onChanged: (_) => setState(() {}),
              ),
              right: _VitalField(
                icon: Icons.height_rounded,
                accent: ClinicColors.tealDark,
                soft: ClinicColors.tealSoft,
                controller: _height,
                label: 'Height',
                suffix: 'cm',
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: Space.md),
            _BmiCard(bmi: bmi),
            if (_data.isLive) ...[
              const SizedBox(height: Space.lg),
              if (largeText) ...[
                OutlinedButton.icon(
                  onPressed: _encounterId == null ? _ensureEncounter : null,
                  icon: const Icon(Icons.play_circle_rounded),
                  label: Text(
                    _encounterId == null
                        ? 'Start consultation'
                        : 'Consultation started',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: Space.md),
                OutlinedButton.icon(
                  onPressed: _saveVitals,
                  icon: const Icon(Icons.monitor_heart_rounded),
                  label: const Text('Save vitals'),
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _encounterId == null ? _ensureEncounter : null,
                        icon: const Icon(Icons.play_circle_rounded),
                        label: Text(
                          _encounterId == null
                              ? 'Start consultation'
                              : 'Consultation started',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _saveVitals,
                        icon: const Icon(Icons.monitor_heart_rounded),
                        label: const Text(
                          'Save vitals',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
        const SizedBox(height: Space.lg),
        _NoteSection(
          index: '03',
          title: 'examination_plan'.tr,
          icon: Icons.medical_services_rounded,
          children: [
            TextField(
              controller: _examination,
              onChanged: (_) => _saveLocalDraft(),
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Examination findings',
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _assessment,
              onChanged: (_) => _saveLocalDraft(),
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Assessment'),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _carePlan,
              onChanged: (_) => _saveLocalDraft(),
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Care plan & follow-up advice',
                hintText: 'Review in 14 days with fasting glucose report',
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        _SignSealCard(signed: _signed, amended: _amended, isLive: _data.isLive),
        const SizedBox(height: Space.lg),
        if (!_signed)
          PrimaryButton(
            label: 'sign_note'.tr,
            icon: Icons.draw_rounded,
            onPressed: _busy
                ? null
                : (role.canPrescribe ||
                        Get.find<ShellController>().can('encounters.finalize')
                    ? _signNote
                    : null),
          )
        else
          OutlinedButton.icon(
            onPressed: _amendNote,
            icon: const Icon(Icons.history_rounded),
            label: Text(
              'amend_note'.tr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        const SizedBox(height: Space.md),
        if (role.canPrescribe)
          OutlinedButton.icon(
            onPressed: () => Get.to<void>(
              () => PrescriptionBuilderScreen(
                encounterId: _encounterId,
                patient: patient,
              ),
            ),
            icon: const Icon(Icons.medication_rounded),
            label: Text(
              'open_prescription'.tr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

class _PatientHero extends StatelessWidget {
  const _PatientHero({
    required this.patient,
    required this.tokenLine,
    required this.inProgress,
  });

  final Patient patient;
  final String tokenLine;
  final bool inProgress;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (patient.patientNumber.isNotEmpty) patient.patientNumber,
      if (patient.ageLabel.isNotEmpty) patient.ageLabel,
      if (patient.sex.isNotEmpty) patient.sex,
      if ((patient.bloodGroup ?? '').isNotEmpty) patient.bloodGroup!,
    ].join(' · ');
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: ClinicColors.cardBorder),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.08),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: ClinicColors.mint.withValues(alpha: 0.55),
                            width: 1.6,
                          ),
                        ),
                        child: AvatarBadge(
                          initials: patient.initials,
                          size: 58,
                        ),
                      ),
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
                                color: ClinicColors.ink,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                height: 1.2,
                              ),
                            ),
                            if (meta.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                meta,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ClinicColors.slate,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      _GlassPill(
                        icon: Icons.confirmation_number_rounded,
                        label: tokenLine,
                        amber: true,
                      ),
                      _GlassPill(
                        icon: inProgress
                            ? Icons.medical_services_rounded
                            : Icons.hourglass_top_rounded,
                        label: inProgress ? 'In consultation' : 'Waiting',
                      ),
                      for (final condition in patient.conditions)
                        _GlassPill(
                          icon: Icons.healing_rounded,
                          label: condition,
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

class _GlassPill extends StatelessWidget {
  const _GlassPill({
    required this.icon,
    required this.label,
    this.amber = false,
  });

  final IconData icon;
  final String label;
  final bool amber;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: ClinicColors.tealSoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: ClinicColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: amber ? ClinicColors.amber : ClinicColors.tealDark,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ClinicColors.ink,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unmissable allergy banner: red gradient, white text, icon + label.
class _AllergyBanner extends StatelessWidget {
  const _AllergyBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: text,
      child: Container(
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
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: const Icon(
                Icons.warning_rounded,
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
                    'allergy'.tr.toUpperCase(),
                    style: const TextStyle(
                      color: Color(0xFFFFD9D2),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      height: 1.35,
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

class _NoteSection extends StatelessWidget {
  const _NoteSection({
    required this.index,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
  });

  final String index;
  final String title;
  final IconData icon;
  final List<Widget> children;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: heroGradient,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: ClinicColors.mint, size: 22),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'STEP $index',
                      style: const TextStyle(
                        color: ClinicColors.amber,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.3,
                      ),
                    ),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                        letterSpacing: -0.2,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          ...children,
        ],
      ),
    );
  }
}

class _VitalPair extends StatelessWidget {
  const _VitalPair({
    required this.left,
    required this.right,
    required this.largeText,
  });

  final Widget left;
  final Widget right;
  final bool largeText;

  @override
  Widget build(BuildContext context) {
    if (largeText) {
      return Column(
        children: [
          left,
          const SizedBox(height: Space.md),
          right,
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: Space.md),
          Expanded(child: right),
        ],
      ),
    );
  }
}

class _VitalField extends StatelessWidget {
  const _VitalField({
    required this.icon,
    required this.accent,
    required this.soft,
    required this.controller,
    required this.label,
    required this.suffix,
    this.hint,
    this.onChanged,
  });

  final IconData icon;
  final Color accent;
  final Color soft;
  final TextEditingController controller;
  final String label;
  final String suffix;
  final String? hint;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: soft.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(color: accent.withValues(alpha: 0.20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            onChanged: onChanged,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: ClinicColors.ink,
            ),
            decoration: InputDecoration(
              hintText: hint,
              suffixText: suffix,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.md,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BmiCard extends StatelessWidget {
  const _BmiCard({required this.bmi});

  final double? bmi;

  @override
  Widget build(BuildContext context) {
    final value = bmi;
    final category = value == null
        ? null
        : value < 18.5
            ? 'Underweight'
            : value < 25
                ? 'Healthy range'
                : value < 30
                    ? 'Overweight'
                    : 'Obese range';
    final categoryColor = value == null
        ? ClinicColors.slate
        : value < 18.5
            ? ClinicColors.blue
            : value < 25
                ? ClinicColors.green
                : value < 30
                    ? ClinicColors.amber
                    : ClinicColors.red;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ClinicColors.mintSoft, Color(0xFFF4FBF7)],
        ),
        borderRadius: BorderRadius.circular(Radii.inner + 2),
        border: Border.all(color: ClinicColors.teal.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProgressRing(
                fraction: value == null ? 0 : (value / 40).clamp(0.0, 1.0),
                center: value == null ? '—' : value.toStringAsFixed(1),
                caption: 'BMI',
                size: 80,
                color: categoryColor,
                trackColor: Colors.white.withValues(alpha: 0.75),
                centerColor: ClinicColors.ink,
                captionColor: ClinicColors.slate,
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value == null
                          ? 'BMI — enter weight and height'
                          : 'Body mass index',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Healthy range 18.5 – 24.9',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (category != null) ...[
                      const SizedBox(height: Space.sm),
                      StatusChip(
                        label: category,
                        icon: Icons.info_rounded,
                        color: categoryColor,
                        soft: Colors.white.withValues(alpha: 0.8),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          // BMI scale with marker (14–40 range).
          Semantics(
            label: value == null
                ? 'BMI not calculated'
                : 'BMI ${value.toStringAsFixed(1)}, $category',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final fraction =
                    value == null ? 0.0 : ((value - 14) / 26).clamp(0.0, 1.0);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 10,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(Radii.pill),
                        gradient: const LinearGradient(
                          colors: [
                            ClinicColors.blue,
                            ClinicColors.green,
                            ClinicColors.gold,
                            ClinicColors.red,
                          ],
                          stops: [0, 0.42, 0.62, 1],
                        ),
                      ),
                    ),
                    if (value != null)
                      Positioned(
                        left: (constraints.maxWidth - 18) * fraction,
                        top: -4,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: ClinicColors.ink,
                              width: 2.4,
                            ),
                            boxShadow: softShadow(0.18),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '14',
                style: TextStyle(
                  fontSize: 10.5,
                  color: ClinicColors.slate,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '18.5',
                style: TextStyle(
                  fontSize: 10.5,
                  color: ClinicColors.slate,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '25',
                style: TextStyle(
                  fontSize: 10.5,
                  color: ClinicColors.slate,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '30',
                style: TextStyle(
                  fontSize: 10.5,
                  color: ClinicColors.slate,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '40',
                style: TextStyle(
                  fontSize: 10.5,
                  color: ClinicColors.slate,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SignSealCard extends StatelessWidget {
  const _SignSealCard({
    required this.signed,
    required this.amended,
    required this.isLive,
  });

  final bool signed;
  final bool amended;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.xl),
      child: Row(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: (signed ? ClinicColors.green : ClinicColors.gold)
                        .withValues(alpha: 0.4),
                    width: 1.6,
                  ),
                ),
              ),
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: signed
                      ? const LinearGradient(
                          colors: [ClinicColors.green, ClinicColors.mint],
                        )
                      : const LinearGradient(
                          colors: [ClinicColors.amber, ClinicColors.gold],
                        ),
                  boxShadow: [
                    BoxShadow(
                      color: (signed ? ClinicColors.green : ClinicColors.amber)
                          .withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(
                  signed ? Icons.verified_rounded : Icons.edit_note_rounded,
                  color: Colors.white,
                  size: 27,
                ),
              ),
            ],
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  signed
                      ? (amended
                          ? 'Signed note amended · version 2, original preserved'
                          : 'Note signed · version 1 locked')
                      : isLive
                          ? 'Draft note · autosaved on this device'
                          : 'Draft note · demo',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: ClinicColors.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  signed
                      ? 'Locked. Changes create a new version; the original stays.'
                      : 'Review every section, then sign to lock the note.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          StatusChip(
            label: signed ? 'Signed' : 'Draft',
            icon: signed ? Icons.lock_rounded : Icons.edit_rounded,
            color: signed ? ClinicColors.green : ClinicColors.amber,
            soft: signed ? ClinicColors.greenSoft : ClinicColors.amberSoft,
          ),
        ],
      ),
    );
  }
}

class PrescriptionBuilderScreen extends StatefulWidget {
  const PrescriptionBuilderScreen({super.key, this.encounterId, this.patient});
  final String? encounterId;
  final Patient? patient;

  @override
  State<PrescriptionBuilderScreen> createState() =>
      _PrescriptionBuilderScreenState();
}

class _PrescriptionBuilderScreenState extends State<PrescriptionBuilderScreen> {
  late List<MedicationItem> _items = Get.find<ClinicData>().isLive
      ? <MedicationItem>[]
      : DemoClinicData.instance.draftPrescription();
  String? _prescriptionId;
  String? _prescriptionNumber;
  bool _busy = false;

  /// Live print-data payload for the signed prescription, fetched
  /// once so the preview and the shared text use server clinic,
  /// practitioner, advice and follow-up. Demo mode never fetches.
  Map<String, dynamic>? _printData;
  bool _fetchingPrintData = false;

  static const _demoAdvice = 'Review in 14 days with fasting glucose report.';

  ClinicData get _data => Get.find<ClinicData>();

  Map<String, dynamic> get _printRoot {
    final data = _printData;
    if (data == null) return const {};
    final wrapped = asMap(data['printData']);
    return wrapped.isNotEmpty ? wrapped : data;
  }

  String get _clinicName {
    if (!_data.isLive) return 'Demo Care Clinic';
    final clinic = asMap(_printRoot['clinic']);
    final facility = '${clinic['facilityName'] ?? ''}'.trim();
    if (facility.isNotEmpty) return facility;
    final org = '${clinic['organizationName'] ?? ''}'.trim();
    if (org.isNotEmpty) return org;
    for (final f in _data.session.facilities) {
      if (f.id == _data.facilityId && f.name.isNotEmpty) return f.name;
    }
    return 'ClinicFlow';
  }

  String get _doctorName {
    if (!_data.isLive) return 'Dr. Farhana Rahman';
    final signature = asMap(_printRoot['signatureBlock']);
    final signed = '${signature['practitionerName'] ?? ''}'.trim();
    if (signed.isNotEmpty) return signed;
    final practitioner = asMap(_printRoot['practitioner']);
    final name = [
      '${practitioner['title'] ?? ''}'.trim(),
      '${practitioner['fullName'] ?? ''}'.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    if (name.isNotEmpty) return name;
    return _data.session.user?.displayName ?? '';
  }

  String get _doctorLine {
    if (!_data.isLive) return 'Dr. Farhana Rahman · MBBS · Reg. A-00000';
    final practitioner = asMap(_printRoot['practitioner']);
    final specialty = '${practitioner['specialty'] ?? ''}'.trim();
    final registration =
        '${asMap(_printRoot['signatureBlock'])['registrationNumber'] ?? practitioner['registrationNumber'] ?? ''}'
            .trim();
    return [
      if (_doctorName.isNotEmpty) _doctorName,
      if (specialty.isNotEmpty) specialty,
      if (registration.isNotEmpty) 'Reg. $registration',
    ].join(' · ');
  }

  String? get _advice {
    if (!_data.isLive) return _demoAdvice;
    final advice =
        '${asMap(_printRoot['prescription'])['advice'] ?? ''}'.trim();
    return advice.isEmpty ? null : advice;
  }

  String get _rxNumber =>
      (_prescriptionNumber == null || _prescriptionNumber!.isEmpty)
          ? 'RX-000453'
          : _prescriptionNumber!;

  DateTime get _date {
    final signedAt = DateTime.tryParse(
      '${asMap(_printRoot['prescription'])['signedAt'] ?? ''}',
    );
    return signedAt ?? DateTime.now();
  }

  String get _patientName =>
      widget.patient?.name ?? 'Mohammad Abdul Karim Chowdhury Rahman';

  String get _patientDetail {
    final patient = widget.patient;
    if (patient == null) return '46 years · Male · P-000128';
    return [
      if (patient.ageLabel.isNotEmpty) patient.ageLabel,
      if (patient.sex.isNotEmpty) patient.sex,
      if (patient.patientNumber.isNotEmpty) patient.patientNumber,
    ].join(' · ');
  }

  Future<void> _fetchPrintData() async {
    if (!_data.isLive ||
        _prescriptionId == null ||
        _prescriptionId!.isEmpty ||
        _fetchingPrintData ||
        _printData != null) {
      return;
    }
    _fetchingPrintData = true;
    try {
      final data = await _data.repositories.prescriptionPrintData(
        _prescriptionId!,
      );
      if (mounted) setState(() => _printData = data);
    } catch (_) {
      // Preview and share fall back to the signed preview models;
      // a later Share/Copy tap retries the fetch once more.
    } finally {
      _fetchingPrintData = false;
    }
  }

  /// Share/Copy text: live print-data when available, otherwise
  /// the preview models (demo data, or signed items offline).
  Future<String> _shareText() async {
    final bangla = Get.locale?.languageCode == 'bn';
    if (_data.isLive && _printData == null) await _fetchPrintData();
    final fromServer = _printData == null
        ? null
        : prescriptionShareTextFromPrintData(_printData!, bangla: bangla);
    return fromServer ??
        prescriptionShareTextFromItems(
          clinicName: _clinicName,
          doctorName: _doctorName,
          prescriptionNumber: _rxNumber,
          patientName: _patientName,
          patientDetail: _patientDetail,
          items: _items,
          advice: _advice,
          date: _date,
          bangla: bangla,
        );
  }

  Future<void> _signLive() async {
    if (widget.encounterId == null) {
      showClinicSnack(
        'Start the consultation first, then sign the prescription.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      Map<String, dynamic> created;
      try {
        created = await _data.repositories.createPrescription(
          encounterId: widget.encounterId!,
          items: _items,
          confirmAllergyWarning: _allergyConfirmed,
        );
      } on ApiException catch (e) {
        if (!e.isAllergyWarning || _allergyConfirmed) rethrow;
        if (!mounted) return;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Allergy warning'),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Do not prescribe'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('I confirm — prescribe anyway'),
              ),
            ],
          ),
        );
        if (proceed != true) return;
        _allergyConfirmed = true;
        created = await _data.repositories.createPrescription(
          encounterId: widget.encounterId!,
          items: _items,
          confirmAllergyWarning: true,
        );
      }
      _prescriptionId = '${created['id'] ?? ''}';
      final signed = await _data.repositories.signPrescription(
        _prescriptionId!,
        confirmAllergyWarning: _allergyConfirmed,
      );
      _prescriptionNumber =
          '${signed['prescriptionNumber'] ?? created['prescriptionNumber'] ?? ''}';
      await _data.drafts.clear('prescription');
      if (mounted) setState(() => _signed = true);
      await _fetchPrintData();
      showClinicSnack(
        'Prescription ${_prescriptionNumber!.isEmpty ? '' : '$_prescriptionNumber '}signed.',
      );
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  final _medicine = TextEditingController();
  String _frequency = '1+0+1';
  int _duration = 7;
  bool _allergyConfirmed = false;
  bool _signed = false;

  static const _frequencies = ['1+0+0', '0+0+1', '1+0+1', '1+1+1', '1+1+1+1'];
  static const _durations = [3, 5, 7, 14, 30];

  @override
  void dispose() {
    _medicine.dispose();
    super.dispose();
  }

  bool get _allergyRisk =>
      _medicine.text.toLowerCase().contains('penicillin') ||
      _items.any((item) => item.name.toLowerCase().contains('penicillin'));

  void _addMedicine() {
    final name = _medicine.text.trim();
    if (name.isEmpty) return;
    if (name.toLowerCase().contains('penicillin') && !_allergyConfirmed) {
      showClinicSnack('Allergy warning: confirm before adding Penicillin.');
      setState(() {});
      return;
    }
    setState(() {
      _items = [
        ..._items,
        MedicationItem(
          name: name,
          strength: '—',
          frequency: _frequency,
          durationDays: _duration,
          instruction: 'After food',
        ),
      ];
      _medicine.clear();
      _allergyConfirmed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'prescription_builder'.tr,
      subtitle: widget.patient == null
          ? 'Mohammad Abdul Karim Chowdhury Rahman · P-000128'
          : '${widget.patient!.name} · ${widget.patient!.patientNumber}',
      children: [
        _AllergyBanner(
          text:
              '${'allergy'.tr}: ${(widget.patient?.allergies.isNotEmpty ?? false) ? widget.patient!.allergies.join(', ') : 'Penicillin'}. Matching medicines warn and need explicit confirmation.',
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'medicines'.tr,
          subtitle: _items.isEmpty
              ? 'No medicine added yet'
              : '${_items.length} medicine${_items.length == 1 ? '' : 's'} on this prescription',
        ),
        const SizedBox(height: Space.md),
        if (_items.isEmpty)
          StateView.empty(title: 'No medicine added yet')
        else
          for (var i = 0; i < _items.length; i++) ...[
            AnimatedEntrance(
              delay: Duration(milliseconds: 60 * i),
              child: _MedicineCard(
                index: i,
                item: _items[i],
                signed: _signed,
                onRemove: () => setState(() {
                  _items = [..._items]..removeAt(i);
                }),
              ),
            ),
            const SizedBox(height: Space.md),
          ],
        if (!_signed) ...[
          const SizedBox(height: Space.sm),
          PremiumCard(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(title: 'add_medicine'.tr),
                const SizedBox(height: Space.lg),
                TextField(
                  controller: _medicine,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Add medicine',
                    hintText: 'Try “Penicillin” to see the allergy warning',
                    prefixIcon: Icon(Icons.medication_outlined),
                  ),
                ),
                if (_allergyRisk) ...[
                  const SizedBox(height: Space.md),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Radii.inner),
                      border: Border.all(
                        color: ClinicColors.red.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Material(
                      color: ClinicColors.redSoft,
                      borderRadius: BorderRadius.circular(Radii.inner),
                      child: CheckboxListTile(
                        value: _allergyConfirmed,
                        activeColor: ClinicColors.red,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'I understand this patient is allergic to Penicillin and I still want to add it',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: ClinicColors.red,
                          ),
                        ),
                        onChanged: (value) =>
                            setState(() => _allergyConfirmed = value ?? false),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: Space.lg),
                Text(
                  'frequency'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final frequency in _frequencies)
                      ChoiceChip(
                        label: Text(frequency),
                        selected: _frequency == frequency,
                        onSelected: (_) =>
                            setState(() => _frequency = frequency),
                      ),
                  ],
                ),
                const SizedBox(height: Space.md),
                _FrequencyVisual(frequency: _frequency),
                const SizedBox(height: Space.lg),
                Text(
                  'duration'.tr,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final days in _durations)
                      ChoiceChip(
                        label: Text('$days days'),
                        selected: _duration == days,
                        onSelected: (_) => setState(() => _duration = days),
                      ),
                  ],
                ),
                const SizedBox(height: Space.lg),
                OutlinedButton.icon(
                  onPressed: _addMedicine,
                  icon: const Icon(Icons.add_rounded),
                  label: Text('add_medicine'.tr),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        SectionHeader(title: 'preview'.tr),
        const SizedBox(height: Space.md),
        _PrescriptionPreview(
          items: _items,
          signed: _signed,
          patient: widget.patient,
          prescriptionNumber: _prescriptionNumber,
          clinicName: _clinicName,
          doctorName: _doctorName,
          doctorLine: _doctorLine,
          advice: _advice,
          date: _date,
        ),
        const SizedBox(height: Space.lg),
        if (!_signed)
          PrimaryButton(
            label: 'sign_prescription'.tr,
            icon: Icons.draw_rounded,
            onPressed: _items.isEmpty || _busy
                ? null
                : () {
                    if (_data.isLive) {
                      _signLive();
                    } else {
                      setState(() {
                        _signed = true;
                        _prescriptionNumber = 'RX-000453';
                      });
                      showClinicSnack('Prescription RX-000453 signed (demo).');
                    }
                  },
          )
        else
          // The prescription preview is the one owner of Rx
          // sharing: a text summary via Share, Copy as fallback.
          ShareCopyButtons(
            subject: '${'prescription'.tr} $_rxNumber',
            textProvider: _shareText,
          ),
      ],
    );
  }
}

class _MedicineCard extends StatelessWidget {
  const _MedicineCard({
    required this.index,
    required this.item,
    required this.signed,
    required this.onRemove,
  });

  final int index;
  final MedicationItem item;
  final bool signed;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: heroGradient,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.medication_rounded,
                      color: ClinicColors.mint,
                    ),
                  ),
                  Positioned(
                    right: -6,
                    top: -6,
                    child: Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: ClinicColors.gold,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.name} ${item.strength}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: ClinicColors.ink,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.instruction,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!signed)
                IconButton(
                  tooltip: 'Remove ${item.name}',
                  onPressed: onRemove,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: ClinicColors.red,
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          _DoseDots(frequency: item.frequency),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              StatusChip(
                label: item.frequency,
                icon: Icons.schedule_rounded,
                color: ClinicColors.tealDark,
                soft: ClinicColors.tealSoft,
              ),
              StatusChip(
                label: '${item.durationDays} days',
                icon: Icons.calendar_month_rounded,
                color: ClinicColors.blue,
                soft: ClinicColors.blueSoft,
              ),
              StatusChip(
                label: 'Qty ${item.quantity}',
                icon: Icons.inventory_2_rounded,
                color: ClinicColors.amber,
                soft: ClinicColors.amberSoft,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Compact morning/noon/(evening)/night dose dots for a frequency.
class _DoseDots extends StatelessWidget {
  const _DoseDots({required this.frequency});

  final String frequency;

  @override
  Widget build(BuildContext context) {
    final doses = _dosesFor(frequency);
    final labels = doses.length == 4
        ? ['morning'.tr, 'noon'.tr, 'evening'.tr, 'night'.tr]
        : ['morning'.tr, 'noon'.tr, 'night'.tr];
    final icons = doses.length == 4
        ? const [
            Icons.wb_twilight_rounded,
            Icons.wb_sunny_rounded,
            Icons.wb_cloudy_rounded,
            Icons.nightlight_round,
          ]
        : const [
            Icons.wb_twilight_rounded,
            Icons.wb_sunny_rounded,
            Icons.nightlight_round,
          ];
    return Semantics(
      label: [
        for (var i = 0; i < doses.length; i++) '${labels[i]} ${doses[i]}',
      ].join(', '),
      child: Row(
        children: [
          for (var i = 0; i < doses.length; i++) ...[
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                decoration: BoxDecoration(
                  color: doses[i] > 0
                      ? ClinicColors.tealSoft.withValues(alpha: 0.7)
                      : ClinicColors.surface.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Icon(
                      icons[i],
                      size: 17,
                      color: doses[i] > 0
                          ? ClinicColors.tealDark
                          : ClinicColors.slate.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: doses[i] > 0
                            ? ClinicColors.ink
                            : ClinicColors.slate,
                      ),
                    ),
                    Text(
                      doses[i] > 0 ? '${doses[i]}' : '—',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: doses[i] > 0
                            ? ClinicColors.tealDark
                            : ClinicColors.slate,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < doses.length - 1) const SizedBox(width: Space.sm),
          ],
        ],
      ),
    );
  }
}

List<int> _dosesFor(String frequency) {
  final parts = frequency.split('+');
  if (parts.length == 3 || parts.length == 4) {
    return parts.map((e) => int.tryParse(e.trim()) ?? 0).toList();
  }
  return switch (frequency) {
    'BD' => [1, 0, 1],
    'TDS' => [1, 1, 1],
    'SOS' => [0, 0, 0],
    _ => [1, 0, 0],
  };
}

class _PrescriptionPreview extends StatelessWidget {
  const _PrescriptionPreview({
    required this.items,
    required this.signed,
    this.patient,
    this.prescriptionNumber,
    required this.clinicName,
    required this.doctorName,
    required this.doctorLine,
    this.advice,
    required this.date,
  });

  final List<MedicationItem> items;
  final bool signed;
  final Patient? patient;
  final String? prescriptionNumber;
  final String clinicName;
  final String doctorName;
  final String doctorLine;
  final String? advice;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final patientLine = patient == null
        ? 'Patient: Mohammad Abdul Karim Chowdhury Rahman · 46y · Male'
        : 'Patient: ${patient!.name}'
            '${patient!.ageLabel.isNotEmpty ? ' · ${patient!.ageLabel}' : ''}'
            '${patient!.sex.isNotEmpty ? ' · ${patient!.sex}' : ''}'
            '${patient!.patientNumber.isNotEmpty ? ' · ${patient!.patientNumber}' : ''}';
    final number = (prescriptionNumber == null || prescriptionNumber!.isEmpty)
        ? 'RX-000453'
        : prescriptionNumber!;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: ClinicColors.cardBorder),
        boxShadow: softShadow(0.12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Clinic letterhead band, like real Rx paper.
            Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: const BoxDecoration(gradient: heroGradient),
              child: Row(
                children: [
                  const BrandMark(size: 44),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          clinicName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: Colors.white,
                          ),
                        ),
                        if (doctorLine.isNotEmpty)
                          Text(
                            doctorLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFC7E8DF),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  StatusChip(
                    label: signed ? 'Signed' : 'Draft',
                    icon: signed ? Icons.verified_rounded : Icons.edit_rounded,
                    color: signed ? ClinicColors.green : ClinicColors.amber,
                    soft: signed
                        ? ClinicColors.greenSoft
                        : ClinicColors.amberSoft,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Stack(
                children: [
                  Positioned(
                    right: 0,
                    top: 24,
                    child: Text(
                      '℞',
                      style: TextStyle(
                        fontSize: 110,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.tealSoft.withValues(alpha: 0.45),
                        height: 1,
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        patientLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: ClinicColors.ink,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      const Divider(),
                      const SizedBox(height: Space.md),
                      const Text(
                        '℞',
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          color: ClinicColors.navy,
                          height: 1,
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      if (items.isEmpty)
                        const Text('No medicine added yet.')
                      else
                        for (var i = 0; i < items.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.md),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: ClinicColors.tealSoft,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      color: ClinicColors.tealDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: Space.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${items[i].name} ${items[i].strength}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: ClinicColors.ink,
                                          height: 1.3,
                                        ),
                                      ),
                                      Text(
                                        '${items[i].frequency} · ${items[i].durationDays} days · '
                                        '${items[i].instruction.toLowerCase()} · Qty ${items[i].quantity}',
                                        style: const TextStyle(
                                          color: ClinicColors.slate,
                                          fontSize: 12.5,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      if ((advice ?? '').isNotEmpty) ...[
                        const Divider(),
                        const SizedBox(height: Space.md),
                        Text(
                          'Advice: $advice',
                          style: const TextStyle(
                            color: ClinicColors.slate,
                            height: 1.4,
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.xl),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (signed)
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    width: 66,
                                    height: 66,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: ClinicColors.teal.withValues(
                                          alpha: 0.45,
                                        ),
                                        width: 1.6,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 54,
                                    height: 54,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: heroGradient,
                                      border: Border.all(
                                        color: ClinicColors.mint.withValues(
                                          alpha: 0.6,
                                        ),
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.verified_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                  ),
                                ],
                              ),
                            const SizedBox(height: Space.sm),
                            Container(
                              width: 150,
                              height: 1.4,
                              color: ClinicColors.cardBorder,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              signed
                                  ? (doctorName.isEmpty ? 'Signed' : doctorName)
                                  : 'Signature pending',
                              style: TextStyle(
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w700,
                                color: signed
                                    ? ClinicColors.navy
                                    : ClinicColors.slate,
                              ),
                            ),
                            Text(
                              'Prescription $number · '
                              '${shareDateLabel(date)}',
                              style: const TextStyle(
                                color: ClinicColors.slate,
                                fontSize: 12,
                              ),
                            ),
                          ],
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

/// Morning / noon / (evening) / night visual for 1+0+1 style frequencies.
class _FrequencyVisual extends StatelessWidget {
  const _FrequencyVisual({required this.frequency});

  final String frequency;

  @override
  Widget build(BuildContext context) {
    final doses = _dosesFor(frequency);
    final slots = doses.length == 4
        ? [
            (Icons.wb_twilight_rounded, 'morning'.tr),
            (Icons.wb_sunny_rounded, 'noon'.tr),
            (Icons.wb_cloudy_rounded, 'evening'.tr),
            (Icons.nightlight_round, 'night'.tr),
          ]
        : [
            (Icons.wb_twilight_rounded, 'morning'.tr),
            (Icons.wb_sunny_rounded, 'noon'.tr),
            (Icons.nightlight_round, 'night'.tr),
          ];
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: ClinicColors.tealSoft.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(Radii.inner + 2),
        border: Border.all(color: ClinicColors.teal.withValues(alpha: 0.20)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < doses.length; i++) ...[
            Expanded(
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: doses[i] > 0 ? heroGradient : null,
                      color: doses[i] > 0 ? null : Colors.white,
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: doses[i] > 0
                            ? Colors.transparent
                            : ClinicColors.cardBorder,
                      ),
                      boxShadow: doses[i] > 0 ? softShadow(0.14) : null,
                    ),
                    child: Icon(
                      slots[i].$1,
                      color:
                          doses[i] > 0 ? ClinicColors.mint : ClinicColors.slate,
                      size: 25,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    slots[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color:
                          doses[i] > 0 ? ClinicColors.ink : ClinicColors.slate,
                    ),
                  ),
                  Text(
                    doses[i] > 0 ? '${doses[i]} dose' : '—',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (i < doses.length - 1)
              const Icon(
                Icons.add_rounded,
                color: ClinicColors.slate,
                size: 18,
              ),
          ],
        ],
      ),
    );
  }
}
