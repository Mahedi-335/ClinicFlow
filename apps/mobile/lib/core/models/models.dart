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
  });

  final String id;
  final String token;
  final String patientName;
  final String practitionerName;
  final String room;
  final QueueStatus status;
  final int recallCount;
  final bool priority;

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
    );
  }
}

class TimelineEvent {
  const TimelineEvent({
    required this.title,
    required this.subtitle,
    required this.when,
    required this.kind,
  });

  final String title;
  final String subtitle;
  final String when;

  /// appointment | encounter | prescription | invoice | document | result
  final String kind;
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
    );
  }
}

class InvoiceLine {
  const InvoiceLine(this.label, this.amountMinor);
  final String label;
  final int amountMinor;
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
  });

  final String id;
  final String number;
  final String patientName;
  final List<InvoiceLine> lines;
  final int discountMinor;
  final int taxMinor;
  final int paidMinor;

  /// null | requested | approved | rejected
  final String? refundState;

  int get subtotalMinor =>
      lines.fold<int>(0, (sum, line) => sum + line.amountMinor);
  int get totalMinor => subtotalMinor - discountMinor + taxMinor;
  int get balanceMinor => totalMinor - paidMinor;

  Invoice copyWith({int? paidMinor, String? refundState}) {
    return Invoice(
      id: id,
      number: number,
      patientName: patientName,
      lines: lines,
      discountMinor: discountMinor,
      taxMinor: taxMinor,
      paidMinor: paidMinor ?? this.paidMinor,
      refundState: refundState ?? this.refundState,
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
