/// UI models mirroring backend resources (docs/openapi.json).
/// Phase 9 maps API JSON onto these same shapes; screens never change.
library;

enum AppointmentStatus {
  requested,
  confirmed,
  checkedIn,
  inProgress,
  completed,
  cancelled,
  noShow,
}

enum QueueStatus { waiting, called, serving, skipped, completed, cancelled }

class Patient {
  const Patient({
    required this.id,
    required this.patientNumber,
    required this.name,
    required this.phone,
    required this.ageLabel,
    required this.sex,
    this.bloodGroup,
    this.allergies = const [],
    this.conditions = const [],
    this.emergencyContact,
    this.version = 1,
    this.dateOfBirth,
    this.createdAt,
  });

  final String id;
  final String patientNumber;
  final String name;
  final String phone;
  final String ageLabel;
  final String sex;
  final String? bloodGroup;
  final List<String> allergies;
  final List<String> conditions;
  final String? emergencyContact;
  final int version;
  final String? dateOfBirth;

  /// Registration time from the API (`createdAt`); null in demo data.
  final DateTime? createdAt;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

class Appointment {
  const Appointment({
    required this.id,
    required this.patientName,
    required this.patientNumber,
    required this.practitionerName,
    required this.room,
    required this.timeLabel,
    required this.status,
    this.token,
    this.reasonCategory = 'General consultation',
    this.patientId = '',
    this.practitionerId = '',
    this.facilityId = '',
    this.startsAt,
  });

  final String id;
  final String patientName;
  final String patientNumber;
  final String practitionerName;
  final String room;
  final String timeLabel;
  final AppointmentStatus status;
  final String? token;
  final String reasonCategory;
  final String patientId;
  final String practitionerId;
  final String facilityId;
  final DateTime? startsAt;

  Appointment copyWith({AppointmentStatus? status, String? timeLabel}) {
    return Appointment(
      id: id,
      patientName: patientName,
      patientNumber: patientNumber,
      practitionerName: practitionerName,
      room: room,
      timeLabel: timeLabel ?? this.timeLabel,
      status: status ?? this.status,
      token: token,
      reasonCategory: reasonCategory,
      patientId: patientId,
      practitionerId: practitionerId,
      facilityId: facilityId,
      startsAt: startsAt,
    );
  }
}

class QueueEntry {
  const QueueEntry({
    required this.id,
    required this.token,
    required this.patientName,
    required this.practitionerName,
    required this.room,
    required this.status,
    this.recallCount = 0,
    this.priority = false,
    this.queueId = '',
    this.appointmentId = '',
    this.patientId = '',
  });

  final String id;
  final String token;
  final String patientName;
  final String practitionerName;
  final String room;
  final QueueStatus status;
  final int recallCount;
  final bool priority;
  final String queueId;
  final String appointmentId;
  final String patientId;

  QueueEntry copyWith({QueueStatus? status, int? recallCount}) {
    return QueueEntry(
      id: id,
      token: token,
      patientName: patientName,
      practitionerName: practitionerName,
      room: room,
      status: status ?? this.status,
      recallCount: recallCount ?? this.recallCount,
      priority: priority,
      queueId: queueId,
      appointmentId: appointmentId,
      patientId: patientId,
    );
  }
}

class TimelineEvent {
  const TimelineEvent({
    required this.title,
    required this.subtitle,
    required this.when,
    required this.kind,
    this.at,
  });

  final String title;
  final String subtitle;
  final String when;

  /// appointment | encounter | prescription | invoice | document |
  /// result | allergy | condition | history | registration
  final String kind;

  /// Sort key for live events; null for demo events (already ordered).
  final DateTime? at;
}

/// Patient document metadata. Mirrors the backend `publicDocument`
/// shape: storage key and original file name are never returned, so
/// [title] is the display name.
class PatientDocument {
  const PatientDocument({
    required this.id,
    required this.patientId,
    required this.documentType,
    required this.title,
    required this.mimeType,
    required this.sizeBytes,
    this.createdAt,
    this.isDemo = false,
  });

  final String id;
  final String patientId;

  /// prescription | lab_report | imaging | referral | consent |
  /// identity | other
  final String documentType;
  final String title;
  final String mimeType;
  final int sizeBytes;
  final DateTime? createdAt;
  final bool isDemo;

  String get typeLabel => documentTypeLabel(documentType);
  String get sizeLabel => formatBytes(sizeBytes);
  bool get isPdf => mimeType == 'application/pdf';
}

String documentTypeLabel(String type) => switch (type) {
      'prescription' => 'Prescription',
      'lab_report' => 'Lab report',
      'imaging' => 'Imaging',
      'referral' => 'Referral',
      'consent' => 'Consent',
      'identity' => 'Identity',
      _ => 'Document',
    };

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class MedicationItem {
  const MedicationItem({
    required this.name,
    required this.strength,
    required this.frequency,
    required this.durationDays,
    required this.instruction,
  });

  final String name;
  final String strength;

  /// Human pattern such as 1+0+1.
  final String frequency;
  final int durationDays;
  final String instruction;

  int get quantity {
    final perDay = frequency
        .split('+')
        .map((part) => int.tryParse(part.trim()) ?? 0)
        .fold<int>(0, (sum, value) => sum + value);
    return perDay * durationDays;
  }
}

class DiagnosticOrder {
  const DiagnosticOrder({
    required this.id,
    required this.patientName,
    required this.testName,
    required this.status,
    this.resultValue,
    this.unit,
    this.flag,
    this.enteredBy,
    this.orderId = '',
    this.itemId = '',
    this.resultId,
    this.patientId = '',
    this.createdAt,
  });

  final String id;
  final String patientName;
  final String testName;

  /// ordered | collected | processing | completed | reviewed | cancelled
  final String status;
  final String? resultValue;
  final String? unit;

  /// normal | high | low | critical
  final String? flag;
  final String? enteredBy;
  final String orderId;
  final String itemId;
  final String? resultId;
  final String patientId;

  /// Order creation time from the API; null in demo data.
  final DateTime? createdAt;

  DiagnosticOrder copyWith({
    String? status,
    String? resultValue,
    String? unit,
    String? flag,
    String? enteredBy,
  }) {
    return DiagnosticOrder(
      id: id,
      patientName: patientName,
      testName: testName,
      status: status ?? this.status,
      resultValue: resultValue ?? this.resultValue,
      unit: unit ?? this.unit,
      flag: flag ?? this.flag,
      enteredBy: enteredBy ?? this.enteredBy,
      orderId: orderId,
      itemId: itemId,
      resultId: resultId,
      patientId: patientId,
      createdAt: createdAt,
    );
  }
}

class InvoiceLine {
  const InvoiceLine(this.label, this.amountMinor);
  final String label;
  final int amountMinor;
}

/// One append-only invoice adjustment (backend `invoice_adjustments`).
/// [kind] is credit | write_off | debit; credit and write-off reduce
/// what the patient owes, debit increases it. [amountMinor] is always
/// positive; [signedMinor] carries the balance effect.
class InvoiceAdjustment {
  const InvoiceAdjustment({
    required this.id,
    required this.kind,
    required this.amountMinor,
    required this.reason,
    this.createdAt,
  });

  final String id;
  final String kind;
  final int amountMinor;
  final String reason;
  final DateTime? createdAt;

  int get signedMinor => kind == 'debit' ? amountMinor : -amountMinor;
}

/// One refund request and its decision (backend `refunds`).
/// [status] is requested | approved | rejected. Approval is blocked
/// for the requester server-side; the UI mirrors that rule.
class InvoiceRefund {
  const InvoiceRefund({
    required this.id,
    required this.amountMinor,
    required this.reason,
    required this.status,
    this.method = 'cash',
    this.requestedByUserId = '',
    this.decisionNote,
    this.createdAt,
  });

  final String id;
  final int amountMinor;
  final String reason;
  final String status;
  final String method;
  final String requestedByUserId;
  final String? decisionNote;
  final DateTime? createdAt;

  bool get isPending => status == 'requested';

  InvoiceRefund copyWith({String? status, String? decisionNote}) {
    return InvoiceRefund(
      id: id,
      amountMinor: amountMinor,
      reason: reason,
      status: status ?? this.status,
      method: method,
      requestedByUserId: requestedByUserId,
      decisionNote: decisionNote ?? this.decisionNote,
      createdAt: createdAt,
    );
  }
}

class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    required this.patientName,
    required this.lines,
    required this.discountMinor,
    required this.taxMinor,
    required this.paidMinor,
    this.refundState,
    this.status = 'issued',
    this.patientId = '',
    this.currency = 'BDT',
    this.createdAt,
    this.adjustmentMinor = 0,
    this.adjustments = const [],
    this.refunds = const [],
  });

  final String id;
  final String number;
  final String patientName;
  final List<InvoiceLine> lines;
  final int discountMinor;
  final int taxMinor;

  /// Net paid: payments minus approved refunds (server-calculated).
  final int paidMinor;

  /// Legacy summary when no refund records are loaded:
  /// null | requested | approved | rejected. Prefer
  /// [effectiveRefundState], which reads [refunds] first.
  final String? refundState;
  final String status;
  final String patientId;
  final String currency;

  /// Invoice creation time from the API; null in demo data.
  final DateTime? createdAt;

  /// Signed sum of adjustments: negative for credit/write-off.
  final int adjustmentMinor;
  final List<InvoiceAdjustment> adjustments;
  final List<InvoiceRefund> refunds;

  int get subtotalMinor =>
      lines.fold<int>(0, (sum, line) => sum + line.amountMinor);
  int get totalMinor => subtotalMinor - discountMinor + taxMinor;

  /// What the patient actually owes after adjustments.
  int get payableMinor => totalMinor + adjustmentMinor;
  int get balanceMinor => payableMinor - paidMinor;

  InvoiceRefund? get pendingRefund {
    for (final refund in refunds) {
      if (refund.isPending) return refund;
    }
    return null;
  }

  String? get effectiveRefundState =>
      pendingRefund?.status ??
      (refunds.isEmpty ? refundState : refunds.last.status);

  /// Still refundable: net paid minus amounts already requested.
  /// Mirrors the backend rule (gross - approved - pending).
  int get refundableMinor {
    final pending = refunds
        .where((r) => r.isPending)
        .fold<int>(0, (sum, r) => sum + r.amountMinor);
    final value = paidMinor - pending;
    return value < 0 ? 0 : value;
  }

  Invoice copyWith({
    int? paidMinor,
    String? refundState,
    int? adjustmentMinor,
    List<InvoiceAdjustment>? adjustments,
    List<InvoiceRefund>? refunds,
    String? status,
  }) {
    return Invoice(
      id: id,
      number: number,
      patientName: patientName,
      lines: lines,
      discountMinor: discountMinor,
      taxMinor: taxMinor,
      paidMinor: paidMinor ?? this.paidMinor,
      refundState: refundState ?? this.refundState,
      status: status ?? this.status,
      patientId: patientId,
      currency: currency,
      createdAt: createdAt,
      adjustmentMinor: adjustmentMinor ?? this.adjustmentMinor,
      adjustments: adjustments ?? this.adjustments,
      refunds: refunds ?? this.refunds,
    );
  }
}

/// Money is integer minor units end to end, exactly like the backend.
String formatMoney(int minor, {String symbol = '৳'}) {
  final negative = minor < 0;
  final abs = minor.abs();
  final whole = (abs ~/ 100).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (match) => '${match[1]},',
  );
  final cents = (abs % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$symbol$grouped.$cents';
}
