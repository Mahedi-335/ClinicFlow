import '../models/models.dart';
import 'api_repositories.dart'
    show AppNotification, PatientNotificationPreferences;

/// Repository boundary: Phase 8 ships demo implementations with clearly
/// labelled demo data. Phase 9 swaps in API repositories (same
/// interfaces, secure token storage, WebSocket) without UI rewrites.
abstract interface class PatientRepository {
  List<Patient> search(String query);
  List<TimelineEvent> timeline(String patientId);
}

abstract interface class AppointmentRepository {
  List<Appointment> today();
  List<String> availableSlots();
}

abstract interface class QueueRepository {
  List<QueueEntry> entries();
}

abstract interface class ClinicalRepository {
  List<MedicationItem> draftPrescription();
  List<DiagnosticOrder> diagnosticOrders();
}

abstract interface class BillingRepository {
  List<Invoice> invoices();
}

class DemoClinicData
    implements
        PatientRepository,
        AppointmentRepository,
        QueueRepository,
        ClinicalRepository,
        BillingRepository {
  DemoClinicData._();
  static final instance = DemoClinicData._();

  static const doctorName = 'Dr. Farhana Rahman';
  static const room = 'Room 3';

  final _patients = const <Patient>[
    Patient(
      id: 'p1',
      patientNumber: 'P-000128',
      name: 'Mohammad Abdul Karim Chowdhury Rahman',
      phone: '01712-345678',
      ageLabel: '46 years',
      sex: 'Male',
      bloodGroup: 'B+',
      allergies: ['Penicillin'],
      conditions: ['Type 2 diabetes', 'Hypertension'],
      emergencyContact: 'Fatema Begum · 01812-345678',
    ),
    Patient(
      id: 'p2',
      patientNumber: 'P-000129',
      name: 'আয়েশা সিদ্দিকা খাতুন',
      phone: '01912-345678',
      ageLabel: '31 years',
      sex: 'Female',
      bloodGroup: 'O+',
      allergies: [],
      conditions: ['Asthma'],
      emergencyContact: 'Rahim Uddin · 01612-345678',
    ),
    Patient(
      id: 'p3',
      patientNumber: 'P-000130',
      name: 'Tanvir Hasan',
      phone: '01512-345678',
      ageLabel: '8 years',
      sex: 'Male',
      bloodGroup: 'A+',
      allergies: ['Dust'],
      conditions: [],
    ),
    Patient(
      id: 'p4',
      patientNumber: 'P-000131',
      name: 'Nasrin Akter',
      phone: '01312-345678',
      ageLabel: '58 years',
      sex: 'Female',
      bloodGroup: 'AB+',
      allergies: ['Sulfa'],
      conditions: ['Hypothyroidism'],
    ),
  ];

  @override
  List<Patient> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return _patients;
    return _patients
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              p.phone.replaceAll('-', '').contains(q.replaceAll('-', '')) ||
              p.patientNumber.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  List<TimelineEvent> timeline(String patientId) => const [
        TimelineEvent(
          title: 'Consultation completed',
          subtitle: 'Dr. Farhana Rahman · follow-up in 14 days',
          when: 'Today, 10:24 AM',
          kind: 'encounter',
        ),
        TimelineEvent(
          title: 'Prescription RX-000452 signed',
          subtitle: '3 medicines · 7 days',
          when: 'Today, 10:31 AM',
          kind: 'prescription',
        ),
        TimelineEvent(
          title: 'HbA1c result reviewed',
          subtitle: '7.8% · high',
          when: 'Yesterday, 4:10 PM',
          kind: 'result',
        ),
        TimelineEvent(
          title: 'Invoice INV-000891 paid',
          subtitle: '৳800.00 · cash',
          when: '12 Dec, 11:02 AM',
          kind: 'invoice',
        ),
        TimelineEvent(
          title: 'Appointment booked',
          subtitle: 'General consultation · Room 3',
          when: '10 Dec, 9:15 AM',
          kind: 'appointment',
        ),
        TimelineEvent(
          title: 'Old report uploaded',
          subtitle: 'blood-report.pdf · private document',
          when: '2 Dec, 1:40 PM',
          kind: 'document',
        ),
      ];

  /// Demo documents per patient. Uploads in demo mode are added here
  /// locally and labelled demo; nothing leaves the device.
  final _documents = <String, List<PatientDocument>>{
    'p1': [
      PatientDocument(
        id: 'demo-doc-1',
        patientId: 'p1',
        documentType: 'lab_report',
        title: 'blood-report.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 248 * 1024,
        createdAt: DateTime(2026, 12, 2, 13, 40),
        isDemo: true,
      ),
      PatientDocument(
        id: 'demo-doc-2',
        patientId: 'p1',
        documentType: 'prescription',
        title: 'Old prescription photo.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: 1120 * 1024,
        createdAt: DateTime(2026, 11, 18, 9, 5),
        isDemo: true,
      ),
    ],
  };

  List<PatientDocument> documents(String patientId) =>
      List.unmodifiable(_documents[patientId] ?? const []);

  PatientDocument addDemoDocument({
    required String patientId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    String documentType = 'other',
  }) {
    final document = PatientDocument(
      id: 'demo-doc-${DateTime.now().microsecondsSinceEpoch}',
      patientId: patientId,
      documentType: documentType,
      title: fileName,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      createdAt: DateTime.now(),
      isDemo: true,
    );
    (_documents[patientId] ??= []).insert(0, document);
    return document;
  }

  @override
  List<Appointment> today() => const [
        Appointment(
          id: 'a1',
          patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
          patientNumber: 'P-000128',
          practitionerName: doctorName,
          room: room,
          timeLabel: '10:00 AM',
          status: AppointmentStatus.inProgress,
          token: 'A-014',
        ),
        Appointment(
          id: 'a2',
          patientName: 'আয়েশা সিদ্দিকা খাতুন',
          patientNumber: 'P-000129',
          practitionerName: doctorName,
          room: room,
          timeLabel: '10:15 AM',
          status: AppointmentStatus.checkedIn,
          token: 'A-015',
        ),
        Appointment(
          id: 'a3',
          patientName: 'Tanvir Hasan',
          patientNumber: 'P-000130',
          practitionerName: doctorName,
          room: room,
          timeLabel: '10:30 AM',
          status: AppointmentStatus.confirmed,
        ),
        Appointment(
          id: 'a4',
          patientName: 'Nasrin Akter',
          patientNumber: 'P-000131',
          practitionerName: doctorName,
          room: room,
          timeLabel: '10:45 AM',
          status: AppointmentStatus.requested,
        ),
        Appointment(
          id: 'a5',
          patientName: 'Shafiqul Islam',
          patientNumber: 'P-000097',
          practitionerName: doctorName,
          room: room,
          timeLabel: '9:30 AM',
          status: AppointmentStatus.noShow,
        ),
      ];

  @override
  List<String> availableSlots() => const [
        '11:00 AM',
        '11:15 AM',
        '11:30 AM',
        '12:00 PM',
        '12:15 PM',
      ];

  @override
  List<QueueEntry> entries() => const [
        QueueEntry(
          id: 'q1',
          token: 'A-014',
          patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
          practitionerName: doctorName,
          room: room,
          status: QueueStatus.serving,
        ),
        QueueEntry(
          id: 'q2',
          token: 'A-015',
          patientName: 'আয়েশা সিদ্দিকা খাতুন',
          practitionerName: doctorName,
          room: room,
          status: QueueStatus.called,
          recallCount: 1,
        ),
        QueueEntry(
          id: 'q3',
          token: 'A-016',
          patientName: 'Tanvir Hasan',
          practitionerName: doctorName,
          room: room,
          status: QueueStatus.waiting,
          priority: true,
        ),
        QueueEntry(
          id: 'q4',
          token: 'A-017',
          patientName: 'Nasrin Akter',
          practitionerName: doctorName,
          room: room,
          status: QueueStatus.waiting,
        ),
        QueueEntry(
          id: 'q5',
          token: 'A-013',
          patientName: 'Shafiqul Islam',
          practitionerName: doctorName,
          room: room,
          status: QueueStatus.skipped,
        ),
      ];

  @override
  List<MedicationItem> draftPrescription() => const [
        MedicationItem(
          name: 'Metformin',
          strength: '500 mg',
          frequency: '1+0+1',
          durationDays: 30,
          instruction: 'After food',
        ),
        MedicationItem(
          name: 'Amlodipine',
          strength: '5 mg',
          frequency: '1+0+0',
          durationDays: 30,
          instruction: 'Morning, after food',
        ),
      ];

  @override
  List<DiagnosticOrder> diagnosticOrders() => const [
        DiagnosticOrder(
          id: 'd1',
          patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
          testName: 'HbA1c',
          status: 'processing',
        ),
        DiagnosticOrder(
          id: 'd2',
          patientName: 'আয়েশা সিদ্দিকা খাতুন',
          testName: 'CBC',
          status: 'ordered',
        ),
        DiagnosticOrder(
          id: 'd3',
          patientName: 'Nasrin Akter',
          testName: 'TSH',
          status: 'completed',
          resultValue: '8.9',
          unit: 'mIU/L',
          flag: 'high',
          enteredBy: 'Lab Tech Rina',
        ),
        DiagnosticOrder(
          id: 'd4',
          patientName: 'Tanvir Hasan',
          testName: 'Dengue NS1',
          status: 'reviewed',
          resultValue: 'Negative',
          flag: 'normal',
          enteredBy: 'Lab Tech Rina',
        ),
      ];

  @override
  List<Invoice> invoices() => const [
        Invoice(
          id: 'i1',
          number: 'INV-000912',
          patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
          lines: [
            InvoiceLine('Consultation', 80000),
            InvoiceLine('HbA1c', 120000),
          ],
          discountMinor: 20000,
          taxMinor: 0,
          paidMinor: 100000,
        ),
        Invoice(
          id: 'i2',
          number: 'INV-000913',
          patientName: 'আয়েশা সিদ্দিকা খাতুন',
          lines: [InvoiceLine('Consultation', 80000)],
          discountMinor: 0,
          taxMinor: 0,
          paidMinor: 80000,
        ),
        Invoice(
          id: 'i3',
          number: 'INV-000908',
          patientName: 'Nasrin Akter',
          lines: [
            InvoiceLine('Consultation', 80000),
            InvoiceLine('TSH', 90000),
          ],
          discountMinor: 0,
          taxMinor: 8500,
          paidMinor: 50000,
          refundState: 'requested',
          refunds: [
            InvoiceRefund(
              id: 'demo-refund-1',
              amountMinor: 20000,
              reason: 'Duplicate charge at desk (demo)',
              status: 'requested',
              requestedByUserId: 'demo-billing-officer',
            ),
          ],
        ),
      ];

  // Demo notification centre: local only, clearly labelled in the UI.
  // Mark-read/retry mutate this list on the device; nothing is sent.
  final _demoNotifications = <AppNotification>[
    AppNotification(
      id: 'demo-n1',
      title: 'Your turn is coming',
      body: 'Token 5 at Demo Clinic: please go to Room 3.',
      status: 'delivered',
      channel: 'in_app',
      createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
    ),
    AppNotification(
      id: 'demo-n2',
      title: 'Appointment reminder',
      body: 'Reminder: your appointment at Demo Clinic is tomorrow at 10:00.',
      status: 'failed',
      channel: 'sms',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      failureReason: 'SMS provider unavailable (demo)',
    ),
    AppNotification(
      id: 'demo-n3',
      title: 'Report ready',
      body: 'Your report at Demo Clinic is ready. Please contact the clinic.',
      status: 'sent',
      channel: 'email',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      readAt: DateTime.now().subtract(const Duration(hours: 20)),
    ),
  ];

  List<AppNotification> demoNotifications() =>
      List.unmodifiable(_demoNotifications);

  void markDemoNotificationRead(String id) {
    final i = _demoNotifications.indexWhere((n) => n.id == id);
    if (i >= 0 && _demoNotifications[i].isUnread) {
      _demoNotifications[i] =
          _demoNotifications[i].copyWith(readAt: DateTime.now());
    }
  }

  // Demo patient notification preferences: local only, clearly
  // labelled in the UI. Toggles mutate this map on the device;
  // nothing is sent and no live preference is read or written.
  final _demoNotificationPreferences = <String, Map<String, bool>>{};

  PatientNotificationPreferences demoNotificationPreferences(
    String patientId,
  ) =>
      PatientNotificationPreferences(
        optedOutByChannel: Map.of(
          _demoNotificationPreferences[patientId] ?? const {},
        ),
      );

  void setDemoNotificationPreference(
    String patientId, {
    required String channel,
    required bool optedOut,
  }) {
    (_demoNotificationPreferences[patientId] ??= {})[channel] = optedOut;
  }

  void retryDemoNotification(String id) {
    final i = _demoNotifications.indexWhere((n) => n.id == id);
    if (i >= 0 && _demoNotifications[i].canRetry) {
      _demoNotifications[i] = _demoNotifications[i].copyWith(status: 'pending');
    }
  }
}
