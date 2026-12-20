/// Typed shapes for the backend dashboard + reports endpoints
/// (services/api/src/clinic/reports.service.ts, verified Dec 2026):
///
/// - `GET /dashboard?facilityId&date` — appointments{total,byStatus,
///   noShows}, queue{total,byStatus,averageWaitMinutes},
///   consultationsCompleted, revenue{currency,grossCollectedMinor,
///   refundsApprovedMinor,netCollectedMinor,paymentCount},
///   outstandingBalanceMinor. `facilityId` is required by the schema.
/// - `GET /reports/revenue?facilityId&from&to` — rows by
///   date/method/currency {date,method,currency,grossMinor,
///   refundsMinor,netMinor,paymentCount}, summary{...,
///   invoicedTotalMinor,outstandingMinor,byCategory[]}.
/// - `GET /reports/no-show` — rows {date,practitionerId,
///   practitionerName,noShowCount}, summary{totalNoShows}.
/// - `GET /reports/workload` — rows {practitionerId,practitionerName,
///   consultationsCompleted,appointmentsCompleted},
///   summary{totalConsultations}.
/// - `GET /reports/queue-wait` — rows {date,totalEntries,completed,
///   noShowOrCancelled,averageWaitMinutes,maxWaitMinutes,
///   averageServiceMinutes}, summary{totalEntries}.
///
/// `from`/`to` (yyyy-MM-dd, facility-local) are required by
/// reportQuerySchema. Money stays integer minor units end to end.
library;

int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

double? _doubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}');
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : const {};

List<Map<String, dynamic>> _rows(Object? value) => [
      if (value is List)
        for (final row in value)
          if (row is Map) row.cast<String, dynamic>(),
    ];

String? _name(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty || text == 'null' ? null : text;
}

/// yyyy-MM-dd for a local [DateTime] (report query dates).
String reportDate(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

class DashboardKpis {
  const DashboardKpis({
    required this.date,
    required this.appointmentsTotal,
    required this.appointmentsCompleted,
    required this.noShows,
    required this.queueWaiting,
    required this.queueTotal,
    required this.averageWaitMinutes,
    required this.consultationsCompleted,
    required this.revenueNetMinor,
    required this.revenueGrossMinor,
    required this.refundsMinor,
    required this.paymentCount,
    required this.outstandingMinor,
    required this.currency,
  });

  factory DashboardKpis.fromJson(Map<String, dynamic> json) {
    final appointments = _map(json['appointments']);
    final appointmentStatus = _map(appointments['byStatus']);
    final queue = _map(json['queue']);
    final queueStatus = _map(queue['byStatus']);
    final revenue = _map(json['revenue']);
    return DashboardKpis(
      date: '${json['date'] ?? ''}',
      appointmentsTotal: _int(appointments['total']),
      appointmentsCompleted: _int(appointmentStatus['completed']),
      noShows: _int(appointments['noShows']),
      queueWaiting: _int(queueStatus['waiting']),
      queueTotal: _int(queue['total']),
      averageWaitMinutes: _doubleOrNull(queue['averageWaitMinutes']),
      consultationsCompleted: _int(json['consultationsCompleted']),
      revenueNetMinor: _int(revenue['netCollectedMinor']),
      revenueGrossMinor: _int(revenue['grossCollectedMinor']),
      refundsMinor: _int(revenue['refundsApprovedMinor']),
      paymentCount: _int(revenue['paymentCount']),
      outstandingMinor: _int(json['outstandingBalanceMinor']),
      currency: _name(revenue['currency']),
    );
  }

  final String date;
  final int appointmentsTotal;
  final int appointmentsCompleted;
  final int noShows;
  final int queueWaiting;
  final int queueTotal;
  final double? averageWaitMinutes;
  final int consultationsCompleted;
  final int revenueNetMinor;
  final int revenueGrossMinor;
  final int refundsMinor;
  final int paymentCount;
  final int outstandingMinor;
  final String? currency;
}

class RevenueDay {
  const RevenueDay({
    required this.date,
    required this.netMinor,
    required this.grossMinor,
    required this.refundsMinor,
    required this.paymentCount,
  });

  final String date;
  final int netMinor;
  final int grossMinor;
  final int refundsMinor;
  final int paymentCount;
}

class RevenueCategory {
  const RevenueCategory({required this.category, required this.amountMinor});

  final String category;
  final int amountMinor;
}

class RevenueReport {
  const RevenueReport({
    required this.days,
    required this.netCollectedMinor,
    required this.grossCollectedMinor,
    required this.refundsMinor,
    required this.invoicedTotalMinor,
    required this.outstandingMinor,
    required this.byCategory,
    required this.currency,
  });

  /// Rows arrive split by method/currency; the chart needs one net
  /// total per day, so rows are summed by date. (A clinic billing in
  /// several currencies at once would need per-currency charts; the
  /// backend keeps them separate and so does the raw row shape.)
  factory RevenueReport.fromJson(Map<String, dynamic> json) {
    final byDate = <String, RevenueDay>{};
    String? currency;
    for (final row in _rows(json['rows'])) {
      currency ??= _name(row['currency']);
      final date = '${row['date'] ?? ''}';
      if (date.isEmpty) continue;
      final previous = byDate[date];
      byDate[date] = RevenueDay(
        date: date,
        netMinor: (previous?.netMinor ?? 0) + _int(row['netMinor']),
        grossMinor: (previous?.grossMinor ?? 0) + _int(row['grossMinor']),
        refundsMinor: (previous?.refundsMinor ?? 0) + _int(row['refundsMinor']),
        paymentCount: (previous?.paymentCount ?? 0) + _int(row['paymentCount']),
      );
    }
    final summary = _map(json['summary']);
    final days = byDate.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return RevenueReport(
      days: days,
      netCollectedMinor: _int(summary['netCollectedMinor']),
      grossCollectedMinor: _int(summary['grossCollectedMinor']),
      refundsMinor: _int(summary['refundsApprovedMinor']),
      invoicedTotalMinor: _int(summary['invoicedTotalMinor']),
      outstandingMinor: _int(summary['outstandingMinor']),
      byCategory: [
        for (final row in _rows(summary['byCategory']))
          RevenueCategory(
            category: '${row['category'] ?? ''}',
            amountMinor: _int(row['amountMinor']),
          ),
      ]..sort((a, b) => b.amountMinor.compareTo(a.amountMinor)),
      currency: currency,
    );
  }

  final List<RevenueDay> days;
  final int netCollectedMinor;
  final int grossCollectedMinor;
  final int refundsMinor;
  final int invoicedTotalMinor;
  final int outstandingMinor;
  final List<RevenueCategory> byCategory;
  final String? currency;

  bool get isEmpty => days.isEmpty;

  /// Every day in [from]..[to] inclusive, zero-filled, so the chart
  /// shows quiet days instead of silently skipping them.
  List<RevenueDay> filledDays(DateTime from, DateTime to) {
    final byDate = {for (final day in days) day.date: day};
    final filled = <RevenueDay>[];
    var cursor = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    while (!cursor.isAfter(end)) {
      final key = reportDate(cursor);
      filled.add(
        byDate[key] ??
            RevenueDay(
              date: key,
              netMinor: 0,
              grossMinor: 0,
              refundsMinor: 0,
              paymentCount: 0,
            ),
      );
      cursor = cursor.add(const Duration(days: 1));
    }
    return filled;
  }
}

class PractitionerCount {
  const PractitionerCount({
    required this.practitionerId,
    required this.practitionerName,
    required this.primary,
    required this.secondary,
  });

  final String practitionerId;
  final String? practitionerName;

  /// No-shows, or consultations completed (workload).
  final int primary;

  /// Appointments completed (workload); 0 for no-show rows.
  final int secondary;

  String get displayName => practitionerName ?? 'Unknown practitioner';
}

/// No-show rows arrive per day; aggregate to one row per practitioner,
/// busiest first.
List<PractitionerCount> noShowsByPractitioner(Map<String, dynamic> json) {
  final byId = <String, PractitionerCount>{};
  for (final row in _rows(json['rows'])) {
    final id = '${row['practitionerId'] ?? ''}';
    final previous = byId[id];
    byId[id] = PractitionerCount(
      practitionerId: id,
      practitionerName:
          _name(row['practitionerName']) ?? previous?.practitionerName,
      primary: (previous?.primary ?? 0) + _int(row['noShowCount']),
      secondary: 0,
    );
  }
  return byId.values.toList()..sort((a, b) => b.primary.compareTo(a.primary));
}

List<PractitionerCount> workloadByPractitioner(Map<String, dynamic> json) {
  final rows = [
    for (final row in _rows(json['rows']))
      PractitionerCount(
        practitionerId: '${row['practitionerId'] ?? ''}',
        practitionerName: _name(row['practitionerName']),
        primary: _int(row['consultationsCompleted']),
        secondary: _int(row['appointmentsCompleted']),
      ),
  ]..sort((a, b) {
      final byConsultations = b.primary.compareTo(a.primary);
      return byConsultations != 0
          ? byConsultations
          : b.secondary.compareTo(a.secondary);
    });
  return rows;
}

class QueueWaitDay {
  const QueueWaitDay({
    required this.date,
    required this.totalEntries,
    required this.completed,
    required this.cancelled,
    required this.averageWaitMinutes,
    required this.maxWaitMinutes,
    required this.averageServiceMinutes,
  });

  factory QueueWaitDay.fromJson(Map<String, dynamic> json) => QueueWaitDay(
        date: '${json['date'] ?? ''}',
        totalEntries: _int(json['totalEntries']),
        completed: _int(json['completed']),
        cancelled: _int(json['noShowOrCancelled']),
        averageWaitMinutes: _doubleOrNull(json['averageWaitMinutes']),
        maxWaitMinutes: _doubleOrNull(json['maxWaitMinutes']),
        averageServiceMinutes: _doubleOrNull(json['averageServiceMinutes']),
      );

  final String date;
  final int totalEntries;
  final int completed;

  /// Backend counts cancelled queue entries here (named
  /// `noShowOrCancelled`); it is not appointment no-shows.
  final int cancelled;
  final double? averageWaitMinutes;
  final double? maxWaitMinutes;
  final double? averageServiceMinutes;
}

List<QueueWaitDay> queueWaitDays(Map<String, dynamic> json) => [
      for (final row in _rows(json['rows'])) QueueWaitDay.fromJson(row),
    ]..sort((a, b) => a.date.compareTo(b.date));

int reportSummaryInt(Map<String, dynamic> json, String key) =>
    _int(_map(json['summary'])[key]);

/// One load of the Reports screen. Sections are nullable when that
/// source failed (named in [failedSources]) so the rest still shows;
/// a 403 anywhere is thrown by the repository instead, because
/// reports.read gates every section equally.
class ReportsData {
  const ReportsData({
    required this.from,
    required this.to,
    this.kpis,
    this.revenue,
    this.noShows = const [],
    this.totalNoShows = 0,
    this.workload = const [],
    this.totalConsultations = 0,
    this.queueWait = const [],
    this.totalQueueEntries = 0,
    this.failedSources = const [],
  });

  final DateTime from;
  final DateTime to;
  final DashboardKpis? kpis;
  final RevenueReport? revenue;
  final List<PractitionerCount> noShows;
  final int totalNoShows;
  final List<PractitionerCount> workload;
  final int totalConsultations;
  final List<QueueWaitDay> queueWait;
  final int totalQueueEntries;
  final List<String> failedSources;

  bool get isPartial => failedSources.isNotEmpty;

  /// Weighted average wait across the range (by entries), or null
  /// when the backend reported no waits at all.
  double? get averageWaitMinutes {
    var weighted = 0.0;
    var entries = 0;
    for (final day in queueWait) {
      final average = day.averageWaitMinutes;
      if (average != null && day.totalEntries > 0) {
        weighted += average * day.totalEntries;
        entries += day.totalEntries;
      }
    }
    return entries == 0 ? null : weighted / entries;
  }

  double? get averageServiceMinutes {
    var weighted = 0.0;
    var entries = 0;
    for (final day in queueWait) {
      final average = day.averageServiceMinutes;
      if (average != null && day.completed > 0) {
        weighted += average * day.completed;
        entries += day.completed;
      }
    }
    return entries == 0 ? null : weighted / entries;
  }

  double? get maxWaitMinutes {
    double? max;
    for (final day in queueWait) {
      final value = day.maxWaitMinutes;
      if (value != null && (max == null || value > max)) max = value;
    }
    return max;
  }
}
