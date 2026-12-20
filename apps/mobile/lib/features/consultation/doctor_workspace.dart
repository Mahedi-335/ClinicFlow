import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Doctor workspace',
          subtitle: _data.isLive
              ? (_serving == null
                  ? 'Waiting for next patient'
                  : 'Token ${_serving!.token} · ${_serving!.room} · ${_encounterId == null ? 'ready to start' : 'encounter in progress'}')
              : 'Token A-014 · Room 3 · encounter in progress',
        ),
        const SizedBox(height: Space.lg),
        Container(
          padding: const EdgeInsets.all(Space.xl),
          decoration: BoxDecoration(
            gradient: heroGradient,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: ClinicColors.navy.withValues(alpha: 0.26),
                blurRadius: 26,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                const Positioned.fill(child: PulseMotif(opacity: 0.7)),
                Row(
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
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${patient.patientNumber} · ${patient.ageLabel} · '
                            '${patient.sex} · ${patient.bloodGroup}',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (patient.conditions.isNotEmpty)
                            Text(
                              'Conditions: ${patient.conditions.join(', ')}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 12.5,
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
        ),
        const SizedBox(height: Space.md),
        if (patient.allergies.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              color: ClinicColors.redSoft,
              borderRadius: BorderRadius.circular(Radii.inner),
              border:
                  Border.all(color: ClinicColors.red.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_rounded, color: ClinicColors.red),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'Allergy: ${patient.allergies.join(', ')} — check before prescribing',
                    style: const TextStyle(
                      color: ClinicColors.red,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Chief complaint & history'),
        const SizedBox(height: Space.md),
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
        const SizedBox(height: Space.xl),
        const SectionHeader(
          title: 'Vital signs',
          subtitle: 'Nurse or doctor can record; BMI is calculated',
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _systolic,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'BP systolic',
                  hintText: '128',
                  suffixText: 'mmHg',
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: TextField(
                controller: _diastolic,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'BP diastolic',
                  hintText: '82',
                  suffixText: 'mmHg',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _pulse,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Pulse',
                  hintText: '78',
                  suffixText: '/min',
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: TextField(
                controller: _spo2,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'SpO₂',
                  hintText: '98',
                  suffixText: '%',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _weight,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Weight',
                  suffixText: 'kg',
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: TextField(
                controller: _height,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Height',
                  suffixText: 'cm',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        PremiumCard(
          child: Row(
            children: [
              ProgressRing(
                fraction: bmi == null ? 0 : (bmi / 40).clamp(0.0, 1.0),
                center: bmi == null ? '—' : bmi.toStringAsFixed(1),
                caption: 'BMI',
                size: 76,
                color: ClinicColors.teal,
                trackColor: ClinicColors.tealSoft,
                centerColor: ClinicColors.ink,
                captionColor: ClinicColors.slate,
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bmi == null
                          ? 'BMI — enter weight and height'
                          : 'Body mass index',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Healthy range 18.5 – 24.9',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (bmi != null)
                StatusChip(
                  label: bmi < 18.5
                      ? 'Underweight'
                      : bmi < 25
                          ? 'Healthy range'
                          : bmi < 30
                              ? 'Overweight'
                              : 'Obese range',
                  icon: Icons.info_rounded,
                  color: ClinicColors.blue,
                  soft: ClinicColors.blueSoft,
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        if (_data.isLive) ...[
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _encounterId == null ? _ensureEncounter : null,
                  icon: const Icon(Icons.play_circle_rounded),
                  label: Text(
                    _encounterId == null
                        ? 'Start consultation'
                        : 'Consultation started',
                  ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _saveVitals,
                  icon: const Icon(Icons.monitor_heart_rounded),
                  label: const Text('Save vitals'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Examination, assessment & care plan'),
        const SizedBox(height: Space.md),
        TextField(
          controller: _examination,
          onChanged: (_) => _saveLocalDraft(),
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Examination findings'),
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
        const SizedBox(height: Space.lg),
        PremiumCard(
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: _signed
                      ? const LinearGradient(
                          colors: [ClinicColors.green, ClinicColors.mint],
                        )
                      : const LinearGradient(
                          colors: [ClinicColors.amber, ClinicColors.gold],
                        ),
                  boxShadow: [
                    BoxShadow(
                      color: (_signed ? ClinicColors.green : ClinicColors.amber)
                          .withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(
                  _signed ? Icons.verified_rounded : Icons.edit_note_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  _signed
                      ? (_amended
                          ? 'Signed note amended · version 2, original preserved'
                          : 'Note signed · version 1 locked')
                      : _data.isLive
                          ? 'Draft note · autosaved on this device'
                          : 'Draft note · demo',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        if (!_signed)
          PrimaryButton(
            label: 'Sign & finalize note',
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
            label: const Text('Amend signed note'),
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
            label: const Text('Open prescription builder'),
          ),
      ],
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

  ClinicData get _data => Get.find<ClinicData>();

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
      showClinicSnack(
        'Prescription ${_prescriptionNumber!.isEmpty ? '' : '$_prescriptionNumber '}signed.',
      );
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printData() async {
    if (!_data.isLive || _prescriptionId == null) {
      showClinicSnack('Print uses the signed prescription data.');
      return;
    }
    try {
      final data =
          await _data.repositories.prescriptionPrintData(_prescriptionId!);
      showClinicSnack(
        'Print data ready: ${data['prescriptionNumber'] ?? _prescriptionNumber ?? ''}',
      );
    } on ApiException catch (e) {
      showClinicSnack(e.message);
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
      title: 'Prescription builder',
      subtitle: widget.patient == null
          ? 'Mohammad Abdul Karim Chowdhury Rahman · P-000128'
          : '${widget.patient!.name} · ${widget.patient!.patientNumber}',
      children: [
        Container(
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            color: ClinicColors.redSoft,
            borderRadius: BorderRadius.circular(Radii.inner),
            border: Border.all(color: ClinicColors.red.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const Icon(Icons.warning_rounded, color: ClinicColors.red),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Allergy: ${(widget.patient?.allergies.isNotEmpty ?? false) ? widget.patient!.allergies.join(', ') : 'Penicillin'}. Matching medicines warn and need explicit confirmation.',
                  style: const TextStyle(
                    color: ClinicColors.red,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Medicines'),
        const SizedBox(height: Space.md),
        for (var i = 0; i < _items.length; i++) ...[
          PremiumCard(
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: ClinicColors.tealSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.medication_rounded,
                    color: ClinicColors.tealDark,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_items[i].name} ${_items[i].strength}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${_items[i].frequency} · ${_items[i].durationDays} days · '
                        '${_items[i].instruction} · Qty ${_items[i].quantity}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (!_signed)
                  IconButton(
                    tooltip: 'Remove ${_items[i].name}',
                    onPressed: () => setState(() {
                      _items = [..._items]..removeAt(i);
                    }),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        if (!_signed) ...[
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
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _allergyConfirmed,
              activeColor: ClinicColors.red,
              title: const Text(
                'I understand this patient is allergic to Penicillin and I still want to add it',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              onChanged: (value) =>
                  setState(() => _allergyConfirmed = value ?? false),
            ),
          ],
          const SizedBox(height: Space.md),
          const Text(
            'Frequency',
            style: TextStyle(fontWeight: FontWeight.w700),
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
                  onSelected: (_) => setState(() => _frequency = frequency),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          _FrequencyVisual(frequency: _frequency),
          const SizedBox(height: Space.md),
          const Text('Duration', style: TextStyle(fontWeight: FontWeight.w700)),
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
            label: const Text('Add medicine'),
          ),
        ],
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Preview'),
        const SizedBox(height: Space.md),
        _PrescriptionPreview(items: _items, signed: _signed),
        const SizedBox(height: Space.lg),
        if (!_signed)
          PrimaryButton(
            label: 'Sign prescription',
            icon: Icons.draw_rounded,
            onPressed: _items.isEmpty || _busy
                ? null
                : () {
                    if (_data.isLive) {
                      _signLive();
                    } else {
                      setState(() => _signed = true);
                      showClinicSnack('Prescription RX-000453 signed (demo).');
                    }
                  },
          )
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _printData,
                  icon: const Icon(Icons.print_rounded),
                  label: const Text('Print'),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showClinicSnack(
                    'Use Print to share the signed prescription PDF from print data.',
                  ),
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _PrescriptionPreview extends StatelessWidget {
  const _PrescriptionPreview({required this.items, required this.signed});

  final List<MedicationItem> items;
  final bool signed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF2FAF9), Colors.white, Colors.white],
          stops: [0, 0.18, 1],
        ),
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: ClinicColors.cardBorder),
        boxShadow: softShadow(0.10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BrandMark(size: 42, onDark: false),
              const SizedBox(width: Space.md),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Demo Care Clinic',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.navy,
                      ),
                    ),
                    Text(
                      'Dr. Farhana Rahman · MBBS · Reg. A-00000',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ClinicColors.slate, fontSize: 12),
                    ),
                  ],
                ),
              ),
              StatusChip(
                label: signed ? 'Signed' : 'Draft',
                icon: signed ? Icons.verified_rounded : Icons.edit_rounded,
                color: signed ? ClinicColors.green : ClinicColors.amber,
                soft: signed ? ClinicColors.greenSoft : ClinicColors.amberSoft,
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          const Divider(),
          const SizedBox(height: Space.md),
          const Text(
            'Patient: Mohammad Abdul Karim Chowdhury Rahman · 46y · Male',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Space.lg),
          const Text(
            '℞',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: ClinicColors.navy,
            ),
          ),
          const SizedBox(height: Space.sm),
          if (items.isEmpty)
            const Text('No medicine added yet.')
          else
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: Text(
                  '${i + 1}. ${items[i].name} ${items[i].strength} — '
                  '${items[i].frequency}, ${items[i].durationDays} days, '
                  '${items[i].instruction.toLowerCase()} (Qty ${items[i].quantity})',
                  style: const TextStyle(height: 1.4),
                ),
              ),
          const Divider(),
          const SizedBox(height: Space.md),
          const Text(
            'Advice: Review in 14 days with fasting glucose report.',
            style: TextStyle(color: ClinicColors.slate),
          ),
          const SizedBox(height: Space.xl),
          Align(
            alignment: Alignment.centerRight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (signed)
                  Container(
                    width: 54,
                    height: 54,
                    margin: const EdgeInsets.only(bottom: Space.sm),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: heroGradient,
                      border: Border.all(
                        color: ClinicColors.mint.withValues(alpha: 0.6),
                        width: 2,
                      ),
                    ),
                    child: const Icon(
                      Icons.verified_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                Text(
                  signed ? 'Dr. Farhana Rahman' : 'Signature pending',
                  style: TextStyle(
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w700,
                    color: signed ? ClinicColors.navy : ClinicColors.slate,
                  ),
                ),
                const Text(
                  'Prescription RX-000453',
                  style: TextStyle(color: ClinicColors.slate, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Morning / noon / night visual for 1+0+1 style frequencies.
class _FrequencyVisual extends StatelessWidget {
  const _FrequencyVisual({required this.frequency});

  final String frequency;

  @override
  Widget build(BuildContext context) {
    final parts = frequency.split('+');
    final doses = parts.length == 3
        ? parts.map((e) => int.tryParse(e.trim()) ?? 0).toList()
        : switch (frequency) {
            'BD' => [1, 0, 1],
            'TDS' => [1, 1, 1],
            'SOS' => [0, 0, 0],
            _ => [1, 0, 0],
          };
    const slots = [
      (Icons.wb_twilight_rounded, 'Morning'),
      (Icons.wb_sunny_rounded, 'Noon'),
      (Icons.nightlight_round, 'Night'),
    ];
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            Expanded(
              child: Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: doses[i] > 0 ? heroGradient : null,
                      color: doses[i] > 0 ? null : ClinicColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: doses[i] > 0
                            ? Colors.transparent
                            : ClinicColors.cardBorder,
                      ),
                    ),
                    child: Icon(
                      slots[i].$1,
                      color:
                          doses[i] > 0 ? ClinicColors.mint : ClinicColors.slate,
                      size: 24,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    slots[i].$2,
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
            if (i < 2)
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
