import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/models.dart';
import '../../core/models/report_models.dart';
import '../../core/session/clinic_data.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Reports: today's KPIs from `GET /dashboard`, last-7-days revenue /
/// no-show / workload / queue-wait from `GET /reports/*`. Live data
/// needs reports.read (a doctor has none, so the permission state is
/// the honest screen, not a crash). Demo mode shows the same layout
/// with clearly labelled demo numbers. One thing, one place: export
/// jobs live elsewhere, not duplicated here.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.embedded = false});

  /// True when shown as a shell tab (shell already provides nav).
  final bool embedded;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final DateTime _to;
  late final DateTime _from;
  ReportsData? _data;
  bool _loading = false;
  bool _failed = false;
  bool _permissionDenied = false;
  bool _noFacility = false;

  ShellController get _shell => Get.find<ShellController>();
  ClinicData get _clinicData => Get.find<ClinicData>();
  bool get _live => _clinicData.isLive;

  /// Live: the real reports.read permission. Demo: the demo role.
  bool get _allowed =>
      _live ? _shell.can('reports.read') : _shell.role.value.canReports;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _to = DateTime(now.year, now.month, now.day);
    _from = _to.subtract(const Duration(days: 6));
    if (_live && _allowed) {
      _loading = true;
      _load();
    }
  }

  Future<void> _load() async {
    final facilityId = _clinicData.facilityId;
    if (facilityId == null) {
      setState(() {
        _loading = false;
        _noFacility = true;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
      _permissionDenied = false;
      _noFacility = false;
    });
    try {
      final data = await _clinicData.repositories.reportsData(
        facilityId: facilityId,
        from: _from,
        to: _to,
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionDenied = error.statusCode == 403;
        _failed = error.statusCode != 403;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  String get _facilityName {
    final session = _shell.session;
    final id = _clinicData.facilityId;
    for (final facility in session?.facilities ?? const []) {
      if (facility.id == id) return facility.name;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = _live
        ? (_facilityName.isNotEmpty ? _facilityName : 'last_7_days'.tr)
        : 'demo_data'.tr;
    final content = <Widget>[
      if (widget.embedded) ...[
        SlimTitle(title: 'reports'.tr, subtitle: subtitle),
        const SizedBox(height: Space.lg),
      ],
      ..._body(),
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: content,
      );
    }
    return ClinicPage(
      title: 'reports'.tr,
      subtitle: subtitle,
      children: content,
    );
  }

  List<Widget> _body() {
    if (!_allowed || _permissionDenied) return [StateView.permission()];
    if (_noFacility) {
      return [
        StateView(
          icon: Icons.apartment_rounded,
          title: 'reports'.tr,
          message: 'reports_no_facility'.tr,
        ),
      ];
    }
    if (_loading) return [const LoadingView()];
    if (_failed) return [StateView.error(onRetry: _load)];
    final data = _live ? _data : _demoData(_from, _to);
    if (data == null) return [StateView.error(onRetry: _load)];
    return _content(data);
  }

  List<Widget> _content(ReportsData data) {
    final kpis = data.kpis;
    final revenue = data.revenue;
    final symbol = _moneySymbol(kpis?.currency ?? revenue?.currency);
    return [
      _rangeRow(),
      if (data.isPartial) ...[
        const SizedBox(height: Space.sm),
        Row(
          children: [
            const Icon(
              Icons.info_outline_rounded,
              size: 16,
              color: ClinicColors.amber,
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(
                'reports_partial'.tr,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: ClinicColors.slate,
                ),
              ),
            ),
            TextButton(onPressed: _load, child: Text('retry'.tr)),
          ],
        ),
      ],
      if (kpis != null) ...[
        const SizedBox(height: Space.lg),
        EqualMetricRow(
          left: _KpiTile(
            label: 'appointments_today'.tr,
            value: '${kpis.appointmentsTotal}',
            icon: Icons.calendar_month_rounded,
            accent: ClinicColors.blue,
          ),
          right: _KpiTile(
            label: 'completed'.tr,
            value: '${kpis.appointmentsCompleted}',
            icon: Icons.task_alt_rounded,
            accent: ClinicColors.green,
          ),
        ),
        const SizedBox(height: Space.md),
        EqualMetricRow(
          left: _KpiTile(
            label: 'no_show'.tr,
            value: '${kpis.noShows}',
            icon: Icons.person_off_rounded,
            accent: ClinicColors.amber,
          ),
          right: _KpiTile(
            label: 'queue_waiting'.tr,
            value: '${kpis.queueWaiting}',
            icon: Icons.hourglass_top_rounded,
            accent: ClinicColors.violet,
          ),
        ),
        const SizedBox(height: Space.md),
        EqualMetricRow(
          left: _KpiTile(
            label: 'revenue_today'.tr,
            value: formatMoney(kpis.revenueNetMinor, symbol: symbol),
            icon: Icons.payments_rounded,
            accent: ClinicColors.green,
          ),
          right: _KpiTile(
            label: 'outstanding'.tr,
            value: formatMoney(kpis.outstandingMinor, symbol: symbol),
            icon: Icons.account_balance_wallet_rounded,
            accent: ClinicColors.red,
          ),
        ),
      ],
      if (revenue != null) ...[
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'revenue_by_day'.tr,
          subtitle: 'last_7_days'.tr,
        ),
        const SizedBox(height: Space.md),
        PremiumCard(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'net_collected'.tr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ClinicColors.slate,
                      ),
                    ),
                  ),
                  Text(
                    formatMoney(revenue.netCollectedMinor, symbol: symbol),
                    style: const TextStyle(
                      fontFamily: 'Roboto',
                      fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: ClinicColors.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              _RevenueChart(
                days: revenue.filledDays(_from, _to),
                symbol: symbol,
                emptyLabel: 'no_revenue'.tr,
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: Space.xl),
      SectionHeader(
        title: 'no_show_by_doctor'.tr,
        subtitle: '${data.totalNoShows} · ${'last_7_days'.tr}',
      ),
      const SizedBox(height: Space.md),
      _PractitionerCard(
        rows: data.noShows,
        emptyLabel: 'no_no_shows'.tr,
        trailing: (row) => '${row.primary}',
        subtitle: (_) => null,
      ),
      const SizedBox(height: Space.xl),
      SectionHeader(
        title: 'workload'.tr,
        subtitle:
            '${data.totalConsultations} ${'consultations'.tr.toLowerCase()} · ${'last_7_days'.tr}',
      ),
      const SizedBox(height: Space.md),
      _PractitionerCard(
        rows: data.workload,
        emptyLabel: 'no_workload'.tr,
        trailing: (row) => '${row.primary}',
        subtitle: (row) =>
            '${'consultations'.tr} · ${row.secondary} ${'appointments'.tr.toLowerCase()} ${'completed'.tr.toLowerCase()}',
      ),
      const SizedBox(height: Space.xl),
      SectionHeader(
        title: 'queue_wait'.tr,
        subtitle:
            '${data.totalQueueEntries} ${'queue_entries'.tr.toLowerCase()} · ${'last_7_days'.tr}',
      ),
      const SizedBox(height: Space.md),
      PremiumCard(
        padding: const EdgeInsets.all(Space.lg),
        child: data.queueWait.isEmpty
            ? _EmptyLine(label: 'no_queue_data'.tr)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _StatColumn(
                    label: 'avg_wait'.tr,
                    value: _minutes(data.averageWaitMinutes),
                  ),
                  _StatColumn(
                    label: 'avg_service'.tr,
                    value: _minutes(data.averageServiceMinutes),
                  ),
                  _StatColumn(
                    label: 'longest_wait'.tr,
                    value: _minutes(data.maxWaitMinutes),
                  ),
                ],
              ),
      ),
    ];
  }

  Widget _rangeRow() {
    return Row(
      children: [
        Expanded(
          child: Text(
            '${'last_7_days'.tr} · ${_shortDate(_from)} – ${_shortDate(_to)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ClinicColors.slate,
            ),
          ),
        ),
        if (!_live)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: ClinicColors.amberSoft,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: Text(
              'demo_data'.tr.toUpperCase(),
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: ClinicColors.amber,
              ),
            ),
          )
        else
          IconButton(
            tooltip: 'retry'.tr,
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded, color: ClinicColors.ink),
          ),
      ],
    );
  }

  String _minutes(double? value) => value == null
      ? '—'
      : '${value == value.roundToDouble() ? value.toInt() : value.toStringAsFixed(1)} ${'min_short'.tr}';

  String _moneySymbol(String? currency) =>
      currency == null || currency == 'BDT' ? '৳' : '$currency ';

  String _shortDate(DateTime date) => '${date.day} ${_monthShort(date.month)}';

  String _monthShort(int month) => const [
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
      ][month - 1];
}

/// Compact KPI tile: small icon, value, label. Six of these must not
/// push the chart off the first screen, so no tall empty card body.
class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value',
      child: PremiumCard(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [accent, ClinicColors.mint],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(height: Space.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.5,
                  height: 1.05,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: ClinicColors.slate,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: ClinicColors.slate,
        ),
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        label: '$label: $value',
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: ClinicColors.slate,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PractitionerCard extends StatelessWidget {
  const _PractitionerCard({
    required this.rows,
    required this.emptyLabel,
    required this.trailing,
    required this.subtitle,
  });

  final List<PractitionerCount> rows;
  final String emptyLabel;
  final String Function(PractitionerCount row) trailing;
  final String? Function(PractitionerCount row) subtitle;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.lg,
        vertical: Space.sm,
      ),
      child: rows.isEmpty
          ? _EmptyLine(label: emptyLabel)
          : Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: ClinicColors.cardBorder),
                  _row(rows[i]),
                ],
              ],
            ),
    );
  }

  Widget _row(PractitionerCount row) {
    final name = row.practitionerName ?? 'unknown_practitioner'.tr;
    final sub = subtitle(row);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: ClinicColors.tealSoft,
            child: Text(
              _initials(name),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: ClinicColors.tealDark,
              ),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ClinicColors.ink,
                  ),
                ),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: ClinicColors.slate,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: ClinicColors.surface,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: ClinicColors.cardBorder),
            ),
            child: Text(
              trailing(row),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: ClinicColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts = name
        .replaceAll(RegExp(r'^Dr\.?\s+', caseSensitive: false), '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2);
    final initials = parts.map((part) => part[0].toUpperCase()).join();
    return initials.isEmpty ? '?' : initials;
  }
}

/// Clean net-revenue bars: value on top, weekday below, peak in gold.
class _RevenueChart extends StatelessWidget {
  const _RevenueChart({
    required this.days,
    required this.symbol,
    required this.emptyLabel,
  });

  final List<RevenueDay> days;
  final String symbol;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    if (days.every((day) => day.netMinor == 0)) {
      return _EmptyLine(label: emptyLabel);
    }
    final bangla = Get.locale?.languageCode == 'bn';
    final labels = [
      for (final day in days) _weekdayLabel(day.date, bangla: bangla),
    ];
    final values = [
      for (final day in days) _compactMoney(day.netMinor, symbol),
    ];
    return Semantics(
      label: [
        for (var i = 0; i < days.length; i++) '${labels[i]} ${values[i]}',
      ].join(', '),
      child: SizedBox(
        height: 184,
        child: CustomPaint(
          painter: _RevenueBarPainter(
            amounts: [for (final day in days) day.netMinor],
            labels: labels,
            values: values,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }

  String _weekdayLabel(String date, {required bool bangla}) {
    final parsed = DateTime.tryParse(date);
    if (parsed == null) return date;
    const english = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const bengali = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
    return (bangla ? bengali : english)[parsed.weekday - 1];
  }

  String _compactMoney(int minor, String symbol) {
    final taka = minor / 100;
    if (taka.abs() >= 1000) {
      final thousands = taka / 1000;
      final text = thousands == thousands.roundToDouble()
          ? thousands.toInt().toString()
          : thousands.toStringAsFixed(1);
      return '$symbol${text}k';
    }
    return '$symbol${taka.round()}';
  }
}

class _RevenueBarPainter extends CustomPainter {
  _RevenueBarPainter({
    required this.amounts,
    required this.labels,
    required this.values,
  });

  final List<int> amounts;
  final List<String> labels;
  final List<String> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (amounts.isEmpty) return;
    final maxAmount = amounts.reduce(math.max);
    const topPad = 22.0;
    const bottomPad = 24.0;
    final chartHeight = size.height - topPad - bottomPad;
    final slot = size.width / amounts.length;
    final barWidth = math.min(34.0, slot * 0.55);
    final gridPaint = Paint()
      ..color = ClinicColors.cardBorder.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = topPad + chartHeight * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (var i = 0; i < amounts.length; i++) {
      final isPeak = amounts[i] == maxAmount && maxAmount > 0;
      final fraction =
          maxAmount <= 0 ? 0.0 : (amounts[i] / maxAmount).clamp(0.0, 1.0);
      // A zero day still gets a visible baseline tick, not a fake bar.
      final height = math.max(3.0, chartHeight * fraction * 0.92);
      final x = slot * i + (slot - barWidth) / 2;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, topPad + chartHeight - height, barWidth, height),
        topLeft: const Radius.circular(9),
        topRight: const Radius.circular(9),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isPeak
                ? const [Color(0xFFF5C15C), ClinicColors.gold]
                : const [ClinicColors.mint, ClinicColors.tealDark],
          ).createShader(rect.outerRect),
      );
      _drawText(
        canvas,
        values[i],
        centerX: slot * i + slot / 2,
        y: topPad + chartHeight - height - 18,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Bengali', 'sans-serif'],
          color: isPeak ? ClinicColors.amber : ClinicColors.ink,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      );
      _drawText(
        canvas,
        labels[i],
        centerX: slot * i + slot / 2,
        y: topPad + chartHeight + 7,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Bengali', 'sans-serif'],
          color: isPeak ? ClinicColors.ink : ClinicColors.slate,
          fontSize: 11,
          fontWeight: isPeak ? FontWeight.w800 : FontWeight.w500,
        ),
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text, {
    required double centerX,
    required double y,
    required TextStyle style,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(canvas, Offset(centerX - painter.width / 2, y));
  }

  @override
  bool shouldRepaint(covariant _RevenueBarPainter oldDelegate) =>
      oldDelegate.amounts != amounts ||
      oldDelegate.labels != labels ||
      oldDelegate.values != values;
}

/// Labelled demo numbers in the exact live shapes — same visuals,
/// never presented as real clinic data.
ReportsData _demoData(DateTime from, DateTime to) {
  const dailyNet = [
    1240000,
    1585000,
    980000,
    1845000,
    1620000,
    740000,
    1185000,
  ];
  final days = [
    for (var i = 0; i < 7; i++)
      RevenueDay(
        date: reportDate(from.add(Duration(days: i))),
        netMinor: dailyNet[i],
        grossMinor: dailyNet[i],
        refundsMinor: 0,
        paymentCount: 0,
      ),
  ];
  return ReportsData(
    from: from,
    to: to,
    kpis: DashboardKpis(
      date: reportDate(to),
      appointmentsTotal: 24,
      appointmentsCompleted: 15,
      noShows: 2,
      queueWaiting: 6,
      queueTotal: 24,
      averageWaitMinutes: 14,
      consultationsCompleted: 15,
      revenueNetMinor: 1185000,
      revenueGrossMinor: 1235000,
      refundsMinor: 50000,
      paymentCount: 18,
      outstandingMinor: 326000,
      currency: 'BDT',
    ),
    revenue: RevenueReport(
      days: days,
      netCollectedMinor: dailyNet.fold(0, (sum, value) => sum + value),
      grossCollectedMinor: dailyNet.fold(0, (sum, value) => sum + value),
      refundsMinor: 0,
      invoicedTotalMinor: 0,
      outstandingMinor: 326000,
      byCategory: const [],
      currency: 'BDT',
    ),
    noShows: const [
      PractitionerCount(
        practitionerId: 'demo-1',
        practitionerName: 'Dr. Farhana Rahman Chowdhury',
        primary: 4,
        secondary: 0,
      ),
      PractitionerCount(
        practitionerId: 'demo-2',
        practitionerName: 'Dr. Tanvir Hasan',
        primary: 2,
        secondary: 0,
      ),
    ],
    totalNoShows: 6,
    workload: const [
      PractitionerCount(
        practitionerId: 'demo-1',
        practitionerName: 'Dr. Farhana Rahman Chowdhury',
        primary: 86,
        secondary: 92,
      ),
      PractitionerCount(
        practitionerId: 'demo-2',
        practitionerName: 'Dr. Tanvir Hasan',
        primary: 64,
        secondary: 71,
      ),
      PractitionerCount(
        practitionerId: 'demo-3',
        practitionerName: 'Dr. Nusrat Jahan',
        primary: 41,
        secondary: 45,
      ),
    ],
    totalConsultations: 191,
    queueWait: [
      QueueWaitDay(
        date: reportDate(to),
        totalEntries: 148,
        completed: 132,
        cancelled: 9,
        averageWaitMinutes: 14,
        maxWaitMinutes: 38,
        averageServiceMinutes: 11,
      ),
    ],
    totalQueueEntries: 148,
  );
}
