import '../api/clinicflow_api_client.dart';
import '../models/models.dart';

/// Structured plain-text summaries for the receipt screen and the
/// prescription preview — the only two places that share. This is
/// text only: no print layout and no PDF is produced or claimed.
/// Builders are pure so they can be unit-tested without a device;
/// labels follow the app language ([bangla] mirrors the bn locale).

const _months = [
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

/// `21 Dec 2026`, local time.
String shareDateLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

String _clean(Object? value) => '${value ?? ''}'.trim();

int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.tryParse('$value');

/// One receipt line in a share summary.
class ReceiptShareLine {
  const ReceiptShareLine(this.label, this.amountMinor, {this.quantity = 1});

  final String label;
  final int amountMinor;
  final int quantity;
}

String buildReceiptShareText({
  required String clinicName,
  required String invoiceNumber,
  required String patientName,
  String? patientNumber,
  required List<ReceiptShareLine> lines,
  required int subtotalMinor,
  int discountMinor = 0,
  int taxMinor = 0,
  int adjustmentMinor = 0,
  required int totalMinor,
  required int paidMinor,
  required int balanceMinor,
  required DateTime date,
  bool bangla = false,
}) {
  final out = <String>[
    if (clinicName.trim().isNotEmpty) clinicName.trim(),
    '${bangla ? 'রসিদ' : 'Receipt'} $invoiceNumber',
    '${bangla ? 'তারিখ' : 'Date'}: ${shareDateLabel(date)}',
    '${bangla ? 'রোগী' : 'Patient'}: $patientName'
        '${(patientNumber ?? '').trim().isEmpty ? '' : ' · ${patientNumber!.trim()}'}',
    '----------',
    for (final line in lines)
      '- ${line.label}'
          '${line.quantity > 1 ? ' × ${line.quantity}' : ''}'
          ': ${formatMoney(line.amountMinor)}',
    '----------',
    if (discountMinor > 0 || taxMinor > 0)
      '${bangla ? 'উপমোট' : 'Subtotal'}: ${formatMoney(subtotalMinor)}',
    if (discountMinor > 0)
      '${bangla ? 'ছাড়' : 'Discount'}: -${formatMoney(discountMinor)}',
    if (taxMinor > 0) '${bangla ? 'ট্যাক্স' : 'Tax'}: ${formatMoney(taxMinor)}',
    '${bangla ? 'মোট' : 'Total'}: ${formatMoney(totalMinor)}',
    if (adjustmentMinor != 0)
      '${bangla ? 'সমন্বয়' : 'Adjustment'}: ${formatMoney(adjustmentMinor)}',
    if (adjustmentMinor != 0)
      '${bangla ? 'সমন্বয়ের পর দেয়' : 'Payable after adjustment'}: '
          '${formatMoney(totalMinor + adjustmentMinor)}',
    '${bangla ? 'পরিশোধিত' : 'Paid'}: ${formatMoney(paidMinor)}',
    '${bangla ? 'বকেয়া' : 'Balance due'}: ${formatMoney(balanceMinor)}',
    balanceMinor <= 0
        ? (bangla ? 'অবস্থা: সম্পূর্ণ পরিশোধিত' : 'Status: Paid in full')
        : (bangla ? 'অবস্থা: বকেয়া আছে' : 'Status: Balance due'),
    bangla
        ? 'ধন্যবাদ। অনুগ্রহ করে রসিদটি রাখুন।'
        : 'Thank you. Please keep this receipt.',
  ];
  return out.join('\n');
}

/// Demo and live invoices share this path; [clinicName] is the demo
/// clinic in demo mode and the selected facility when live.
String receiptShareTextFromInvoice(
  Invoice invoice, {
  required String clinicName,
  DateTime? date,
  bool bangla = false,
}) {
  return buildReceiptShareText(
    clinicName: clinicName,
    invoiceNumber: invoice.number,
    patientName: invoice.patientName,
    lines: [
      for (final line in invoice.lines)
        ReceiptShareLine(line.label, line.amountMinor),
    ],
    subtotalMinor: invoice.subtotalMinor,
    discountMinor: invoice.discountMinor,
    taxMinor: invoice.taxMinor,
    adjustmentMinor: invoice.adjustmentMinor,
    totalMinor: invoice.totalMinor,
    paidMinor: invoice.paidMinor,
    balanceMinor: invoice.balanceMinor,
    date: date ?? invoice.createdAt ?? DateTime.now(),
    bangla: bangla,
  );
}

/// Live receipt payload (`GET /invoices/:id/receipt`): server clinic,
/// patient and totals win over the list model. Returns null when the
/// payload has no invoice block, so callers can fall back to the model.
String? receiptShareTextFromReceiptData(
  Map<String, dynamic> data, {
  bool bangla = false,
}) {
  final invoice = asMap(data['invoice']);
  if (invoice.isEmpty) return null;
  final clinic = asMap(data['clinic']);
  final patient = asMap(data['patient']);
  final clinicName = _clean(clinic['facilityName']).isNotEmpty
      ? _clean(clinic['facilityName'])
      : _clean(clinic['organizationName']);
  final lines = <ReceiptShareLine>[
    for (final line in asMapList(data['lines']))
      ReceiptShareLine(
        _clean(line['description']).isEmpty
            ? (bangla ? 'সেবা' : 'Service')
            : _clean(line['description']),
        _int(
          line['lineTotalMinor'] ?? line['totalMinor'] ?? line['amountMinor'],
        ),
        quantity: _int(line['quantity'], 1),
      ),
  ];
  return buildReceiptShareText(
    clinicName: clinicName,
    invoiceNumber: _clean(invoice['invoiceNumber']),
    patientName: _clean(patient['name']),
    patientNumber: _clean(patient['patientNumber']),
    lines: lines,
    subtotalMinor: _int(invoice['subtotalMinor']),
    discountMinor: _int(invoice['discountMinor']),
    taxMinor: _int(invoice['taxMinor']),
    adjustmentMinor: _int(invoice['adjustmentMinor']),
    totalMinor: _int(invoice['totalMinor']),
    paidMinor: _int(invoice['paidMinor']),
    balanceMinor: _int(invoice['balanceDueMinor']),
    date: _date(invoice['issuedAt']) ??
        _date(data['generatedAt']) ??
        DateTime.now(),
    bangla: bangla,
  );
}

/// One medicine in a prescription share summary.
class PrescriptionShareItem {
  const PrescriptionShareItem({
    required this.name,
    this.strength = '',
    this.frequency = '',
    this.durationDays = 0,
    this.instruction = '',
    this.quantity,
  });

  final String name;
  final String strength;
  final String frequency;
  final int durationDays;
  final String instruction;
  final int? quantity;
}

String buildPrescriptionShareText({
  required String clinicName,
  String? doctorName,
  required String prescriptionNumber,
  required String patientName,
  String? patientDetail,
  required List<PrescriptionShareItem> items,
  String? advice,
  DateTime? followUpDate,
  required DateTime date,
  bool bangla = false,
}) {
  final out = <String>[
    if (clinicName.trim().isNotEmpty) clinicName.trim(),
    if ((doctorName ?? '').trim().isNotEmpty) doctorName!.trim(),
    '${bangla ? 'প্রেসক্রিপশন' : 'Prescription'} $prescriptionNumber',
    '${bangla ? 'তারিখ' : 'Date'}: ${shareDateLabel(date)}',
    '${bangla ? 'রোগী' : 'Patient'}: $patientName'
        '${(patientDetail ?? '').trim().isEmpty ? '' : ' · ${patientDetail!.trim()}'}',
    '----------',
    bangla ? 'ওষুধ:' : 'Medicines:',
    for (var i = 0; i < items.length; i++) ...[
      '${i + 1}. ${items[i].name}'
          '${items[i].strength.trim().isEmpty || items[i].strength.trim() == '—' ? '' : ' ${items[i].strength.trim()}'}',
      if (_medicineDetail(items[i], bangla: bangla).isNotEmpty)
        '   ${_medicineDetail(items[i], bangla: bangla)}',
    ],
    if ((advice ?? '').trim().isNotEmpty) ...[
      '----------',
      '${bangla ? 'পরামর্শ' : 'Advice'}: ${advice!.trim()}',
    ],
    if (followUpDate != null)
      '${bangla ? 'আবার দেখা' : 'Follow-up'}: ${shareDateLabel(followUpDate)}',
  ];
  return out.join('\n');
}

String _medicineDetail(PrescriptionShareItem item, {required bool bangla}) {
  final parts = <String>[
    if (item.frequency.trim().isNotEmpty) item.frequency.trim(),
    if (item.durationDays > 0)
      bangla ? '${item.durationDays} দিন' : '${item.durationDays} days',
    if (item.instruction.trim().isNotEmpty) item.instruction.trim(),
    if (item.quantity != null && item.quantity! > 0)
      bangla ? 'পরিমাণ ${item.quantity}' : 'Qty ${item.quantity}',
  ];
  return parts.join(' · ');
}

/// Demo and live drafts share this path from the preview models.
String prescriptionShareTextFromItems({
  required String clinicName,
  String? doctorName,
  required String prescriptionNumber,
  required String patientName,
  String? patientDetail,
  required List<MedicationItem> items,
  String? advice,
  DateTime? date,
  bool bangla = false,
}) {
  return buildPrescriptionShareText(
    clinicName: clinicName,
    doctorName: doctorName,
    prescriptionNumber: prescriptionNumber,
    patientName: patientName,
    patientDetail: patientDetail,
    items: [
      for (final item in items)
        PrescriptionShareItem(
          name: item.name,
          strength: item.strength,
          frequency: item.frequency,
          durationDays: item.durationDays,
          instruction: item.instruction,
          quantity: item.quantity,
        ),
    ],
    advice: advice,
    date: date ?? DateTime.now(),
    bangla: bangla,
  );
}

/// Live print-data payload (`GET /prescriptions/:id/print-data`,
/// wrapped in `printData`): server clinic, patient, practitioner,
/// advice and follow-up win over the preview models. Phone and date
/// of birth from the payload are deliberately not shared. Returns
/// null when there is no prescription block, so callers can fall
/// back to the preview models.
String? prescriptionShareTextFromPrintData(
  Map<String, dynamic> data, {
  bool bangla = false,
}) {
  final root =
      asMap(data['printData']).isNotEmpty ? asMap(data['printData']) : data;
  final prescription = asMap(root['prescription']);
  if (prescription.isEmpty) return null;
  final clinic = asMap(root['clinic']);
  final patient = asMap(root['patient']);
  final practitioner = asMap(root['practitioner']);
  final signature = asMap(root['signatureBlock']);
  final clinicName = _clean(clinic['facilityName']).isNotEmpty
      ? _clean(clinic['facilityName'])
      : _clean(clinic['organizationName']);
  final doctor = _clean(signature['practitionerName']).isNotEmpty
      ? _clean(signature['practitionerName'])
      : [
          _clean(practitioner['title']),
          _clean(practitioner['fullName']),
        ].where((part) => part.isNotEmpty).join(' ');
  final registration = _clean(
    signature['registrationNumber'] ?? practitioner['registrationNumber'],
  );
  final items = <PrescriptionShareItem>[
    for (final item in asMapList(prescription['items']))
      PrescriptionShareItem(
        name: _clean(item['medicineName']),
        strength: _clean(item['strength']),
        frequency: _clean(item['frequencyText']).isNotEmpty
            ? _clean(item['frequencyText'])
            : _clean(item['frequencyCode']),
        durationDays: _int(item['durationDays']),
        instruction: _clean(item['instructions']),
        quantity: item['quantity'] == null ? null : _int(item['quantity']),
      ),
  ];
  return buildPrescriptionShareText(
    clinicName: clinicName,
    doctorName: [
      if (doctor.isNotEmpty) doctor,
      if (registration.isNotEmpty)
        bangla ? 'রেজি. $registration' : 'Reg. $registration',
    ].join(' · '),
    prescriptionNumber: _clean(prescription['prescriptionNumber']),
    patientName: _clean(patient['fullName'] ?? patient['name']),
    patientDetail: [
      if (_clean(patient['sex']).isNotEmpty) _clean(patient['sex']),
      if (_clean(patient['patientNumber']).isNotEmpty)
        _clean(patient['patientNumber']),
    ].join(' · '),
    items: items,
    advice: _clean(prescription['advice']),
    followUpDate: _date(prescription['followUpDate']),
    date: _date(prescription['signedAt']) ??
        _date(signature['signedAt']) ??
        _date(root['generatedAt']) ??
        DateTime.now(),
    bangla: bangla,
  );
}
