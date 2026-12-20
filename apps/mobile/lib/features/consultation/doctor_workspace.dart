import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/repositories/repositories.dart';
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
  bool _signed = false;
  bool _amended = false;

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
    if (!role.canClinical) return StateView.permission();
    final patient = DemoClinicData.instance.search('').first;
    final bmi = _bmi;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Doctor workspace',
          subtitle: 'Token A-014 · Room 3 · encounter in progress',
        ),
        const SizedBox(height: Space.lg),
        PremiumCard(
          child: Row(
            children: [
              AvatarBadge(initials: patient.initials, size: 54),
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
                      '${patient.patientNumber} · ${patient.ageLabel} · '
                      '${patient.sex} · ${patient.bloodGroup}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      'Conditions: ${patient.conditions.join(', ')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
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
        const TextField(
          maxLines: 2,
          decoration: InputDecoration(
            labelText: 'Chief complaint',
            hintText: 'Weakness and frequent urination for 2 weeks',
          ),
        ),
        const SizedBox(height: Space.md),
        const TextField(
          maxLines: 3,
          decoration: InputDecoration(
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
            const Expanded(
              child: TextField(
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'BP systolic',
                  hintText: '128',
                  suffixText: 'mmHg',
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            const Expanded(
              child: TextField(
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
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
            const Expanded(
              child: TextField(
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Pulse',
                  hintText: '78',
                  suffixText: '/min',
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            const Expanded(
              child: TextField(
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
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
              const Icon(
                Icons.monitor_weight_rounded,
                color: ClinicColors.tealDark,
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  bmi == null
                      ? 'BMI — enter weight and height'
                      : 'BMI ${bmi.toStringAsFixed(1)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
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
        const SectionHeader(title: 'Examination, assessment & care plan'),
        const SizedBox(height: Space.md),
        const TextField(
          maxLines: 3,
          decoration: InputDecoration(labelText: 'Examination findings'),
        ),
        const SizedBox(height: Space.md),
        const TextField(
          maxLines: 2,
          decoration: InputDecoration(labelText: 'Assessment'),
        ),
        const SizedBox(height: Space.md),
        const TextField(
          maxLines: 2,
          decoration: InputDecoration(
            labelText: 'Care plan & follow-up advice',
            hintText: 'Review in 14 days with fasting glucose report',
          ),
        ),
        const SizedBox(height: Space.lg),
        PremiumCard(
          child: Row(
            children: [
              Icon(
                _signed ? Icons.verified_rounded : Icons.edit_note_rounded,
                color: _signed ? ClinicColors.green : ClinicColors.amber,
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  _signed
                      ? (_amended
                            ? 'Signed note amended · version 2, original preserved'
                            : 'Note signed · version 1 locked')
                      : 'Draft note · autosave in live app',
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
            onPressed: role.canPrescribe
                ? () {
                    setState(() => _signed = true);
                    showClinicSnack('Note signed and locked (demo).');
                  }
                : null,
          )
        else
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _amended = true);
              showClinicSnack(
                'Amendment created. Signed original preserved (demo).',
              );
            },
            icon: const Icon(Icons.history_rounded),
            label: const Text('Amend signed note'),
          ),
        const SizedBox(height: Space.md),
        if (role.canPrescribe)
          OutlinedButton.icon(
            onPressed: () =>
                Get.to<void>(() => const PrescriptionBuilderScreen()),
            icon: const Icon(Icons.medication_rounded),
            label: const Text('Open prescription builder'),
          ),
      ],
    );
  }
}

class PrescriptionBuilderScreen extends StatefulWidget {
  const PrescriptionBuilderScreen({super.key});

  @override
  State<PrescriptionBuilderScreen> createState() =>
      _PrescriptionBuilderScreenState();
}

class _PrescriptionBuilderScreenState extends State<PrescriptionBuilderScreen> {
  late List<MedicationItem> _items = DemoClinicData.instance
      .draftPrescription();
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
      subtitle: 'Mohammad Abdul Karim Chowdhury Rahman · P-000128',
      children: [
        Container(
          padding: const EdgeInsets.all(Space.lg),
          decoration: BoxDecoration(
            color: ClinicColors.redSoft,
            borderRadius: BorderRadius.circular(Radii.inner),
            border: Border.all(color: ClinicColors.red.withValues(alpha: 0.35)),
          ),
          child: const Row(
            children: [
              Icon(Icons.warning_rounded, color: ClinicColors.red),
              SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Allergy: Penicillin. Matching medicines warn and need explicit confirmation.',
                  style: TextStyle(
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
            onPressed: _items.isEmpty
                ? null
                : () {
                    setState(() => _signed = true);
                    showClinicSnack('Prescription RX-000453 signed (demo).');
                  },
          )
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showClinicSnack(
                    'Print uses the signed prescription data in Phase 9.',
                  ),
                  icon: const Icon(Icons.print_rounded),
                  label: const Text('Print'),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      showClinicSnack('Share sheet is wired in Phase 9.'),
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: ClinicColors.cardBorder),
        boxShadow: softShadow(),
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
