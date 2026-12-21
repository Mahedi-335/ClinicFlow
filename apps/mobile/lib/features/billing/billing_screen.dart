import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/api_repositories.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
import '../../core/share/share_copy_buttons.dart';
import '../../core/share/share_text.dart';
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  late List<Invoice> _invoices = DemoClinicData.instance.invoices();

  StatusChip _chip(Invoice invoice) {
    if (invoice.effectiveRefundState == 'requested') {
      return StatusChip(
        label: 'refund_requested'.tr,
        icon: Icons.assignment_return_rounded,
        color: ClinicColors.violet,
        soft: ClinicColors.violetSoft,
      );
    }
    if (invoice.effectiveRefundState == 'approved' &&
        invoice.balanceMinor > 0) {
      return StatusChip(
        label: 'refund_approved'.tr,
        icon: Icons.assignment_return_rounded,
        color: ClinicColors.violet,
        soft: ClinicColors.violetSoft,
      );
    }
    if (invoice.balanceMinor <= 0) {
      return StatusChip(
        label: 'paid'.tr,
        icon: Icons.task_alt_rounded,
        color: ClinicColors.green,
        soft: ClinicColors.greenSoft,
      );
    }
    if (invoice.paidMinor > 0) {
      return const StatusChip(
        label: 'Partially paid',
        icon: Icons.pie_chart_rounded,
        color: ClinicColors.amber,
        soft: ClinicColors.amberSoft,
      );
    }
    return const StatusChip(
      label: 'Unpaid',
      icon: Icons.schedule_rounded,
      color: ClinicColors.red,
      soft: ClinicColors.redSoft,
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = Get.find<ShellController>().role.value;
    final data = Get.find<ClinicData>();
    if (data.isLive) {
      // Refund approvers (e.g. clinic administrator) open billing
      // to decide, even without billing.create/payments.record.
      if (!Get.find<ShellController>().canAny([
        'billing.create',
        'payments.record',
        'refunds.approve',
      ])) {
        return StateView.permission();
      }
      return Obx(() {
        _invoices = data.invoices.toList();
        return _body(context, role);
      });
    }
    if (!role.canBilling) return StateView.permission();
    return _body(context, role);
  }

  Widget _body(BuildContext context, ClinicRole role) {
    final revenue = _invoices.fold<int>(0, (sum, i) => sum + i.paidMinor);
    final outstanding = _invoices.fold<int>(
      0,
      (sum, i) => sum + (i.balanceMinor > 0 ? i.balanceMinor : 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimTitle(
          title: 'billing'.tr,
          subtitle: 'Server-calculated totals · traceable payments',
        ),
        const SizedBox(height: Space.lg),
        _MoneyHero(
          revenue: revenue,
          outstanding: outstanding,
          invoiceCount: _invoices.length,
        ),
        const SizedBox(height: Space.md),
        EqualMetricRow(
          left: MetricCard(
            label: Get.find<ClinicData>().isLive
                ? 'collected'.tr
                : '${'collected'.tr} (demo)',
            value: formatMoney(revenue),
            icon: Icons.payments_rounded,
            accent: ClinicColors.green,
            soft: ClinicColors.greenSoft,
            trend: const [0.25, 0.4, 0.38, 0.6, 0.72, 0.88],
          ),
          right: MetricCard(
            label: 'outstanding'.tr,
            value: formatMoney(outstanding),
            icon: Icons.account_balance_wallet_rounded,
            accent: ClinicColors.red,
            soft: ClinicColors.redSoft,
            trend: const [0.85, 0.75, 0.68, 0.55, 0.45, 0.32],
          ),
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'Invoices',
          subtitle: _invoices.isEmpty
              ? 'Nothing billed yet'
              : '${_invoices.length} invoice${_invoices.length == 1 ? '' : 's'} · tap for payment & receipt',
        ),
        const SizedBox(height: Space.md),
        if (_invoices.isEmpty)
          StateView.empty(title: 'No invoices yet')
        else
          for (var i = 0; i < _invoices.length; i++) ...[
            AnimatedEntrance(
              delay: Duration(milliseconds: 50 * i),
              child: _invoiceCard(context, _invoices[i]),
            ),
            const SizedBox(height: Space.md),
          ],
      ],
    );
  }

  Widget _invoiceCard(BuildContext context, Invoice invoice) {
    final paidOff = invoice.balanceMinor <= 0;
    return PremiumCard(
      padding: EdgeInsets.zero,
      onTap: () async {
        final updated = await Get.to<Invoice>(
          () => InvoiceDetailScreen(invoice: invoice),
        );
        if (updated != null && mounted) {
          setState(() {
            _invoices = [
              for (final i in _invoices)
                if (i.id == updated.id) updated else i,
            ];
          });
        }
      },
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 6,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: paidOff
                      ? [ClinicColors.green, ClinicColors.mint]
                      : invoice.paidMinor > 0
                          ? [ClinicColors.gold, ClinicColors.amber]
                          : [ClinicColors.red, const Color(0xFFE5484D)],
                ),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(Radii.card),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: heroGradient,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.receipt_long_rounded,
                            color: ClinicColors.mint,
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                invoice.number,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16.5,
                                  color: ClinicColors.ink,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              Text(
                                invoice.patientName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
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
                    const SizedBox(height: Space.md),
                    _chip(invoice),
                    const SizedBox(height: Space.md),
                    _BalanceBar(invoice: invoice),
                    const SizedBox(height: Space.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'total'.tr.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.2,
                                  color: ClinicColors.slate,
                                ),
                              ),
                              Text(
                                formatMoney(invoice.totalMinor),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: ClinicColors.slate,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                paidOff
                                    ? 'paid'.tr.toUpperCase()
                                    : 'balance_due'.tr.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.2,
                                  color: paidOff
                                      ? ClinicColors.green
                                      : ClinicColors.red,
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  paidOff
                                      ? 'No balance'
                                      : 'Balance ${formatMoney(invoice.balanceMinor)}',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: paidOff
                                        ? ClinicColors.green
                                        : ClinicColors.red,
                                  ),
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
          ],
        ),
      ),
    );
  }
}

class InvoiceDetailScreen extends StatefulWidget {
  const InvoiceDetailScreen({super.key, required this.invoice});

  final Invoice invoice;

  @override
  State<InvoiceDetailScreen> createState() => _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends State<InvoiceDetailScreen> {
  late Invoice _invoice = widget.invoice;
  String _method = 'Cash';
  final _amount = TextEditingController();
  bool _busy = false;

  /// Sheet/dialog controllers live until this screen closes:
  /// disposing right after pop breaks the exit animation rebuild.
  final _sheetControllers = <TextEditingController>[];

  TextEditingController _sheetController([String? text]) {
    final controller = TextEditingController(text: text);
    _sheetControllers.add(controller);
    return controller;
  }

  static const _methods = [
    ('Cash', Icons.payments_rounded),
    ('Card', Icons.credit_card_rounded),
    ('Bank', Icons.account_balance_rounded),
    ('Mobile banking', Icons.phone_android_rounded),
  ];

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();

  // Permission states mirror the backend exactly. Live: real
  // permission codes. Demo: billing requests, administrator decides
  // (the same separation the backend enforces between users).
  bool get _canAdjust => _data.isLive
      ? _shell.can('billing.create')
      : _shell.role.value.canBilling;
  bool get _canRecordPayment => _data.isLive
      ? _shell.can('payments.record')
      : _shell.role.value.canBilling;
  bool get _canRequestRefund => _data.isLive
      ? _shell.canAny(['payments.record', 'billing.create'])
      : _shell.role.value.canBilling;
  bool get _canApproveRefund => _data.isLive
      ? _shell.can('refunds.approve')
      : _shell.role.value == ClinicRole.administrator;
  bool get _adjustable =>
      _invoice.status != 'draft' && _invoice.status != 'void';

  String get _currentUserId {
    if (_data.isLive) return _shell.session?.user?.userId ?? '';
    return _shell.role.value == ClinicRole.administrator
        ? 'demo-administrator'
        : 'demo-billing-officer';
  }

  @override
  void dispose() {
    _amount.dispose();
    for (final controller in _sheetControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _refreshFromServer() async {
    await _data.refreshInvoices();
    final updated =
        _data.invoices.where((i) => i.id == _invoice.id).firstOrNull;
    if (mounted && updated != null) setState(() => _invoice = updated);
  }

  Future<void> _pay() async {
    final taka = double.tryParse(_amount.text.trim());
    if (taka == null || taka <= 0) {
      showClinicSnack('Enter a payment amount.');
      return;
    }
    final minor = (taka * 100).round();
    final data = _data;
    if (data.isLive) {
      final method = switch (_method) {
        'Card' => 'card',
        'Bank' => 'bank_transfer',
        'Mobile banking' => 'mobile_banking',
        _ => 'cash',
      };
      final key = newIdempotencyKey('payment');
      try {
        await data.repositories.recordPayment(
          _invoice.id,
          amountMinor: minor,
          method: method,
          idempotencyKey: key,
        );
        await _refreshFromServer();
        if (mounted) setState(() => _amount.clear());
        showClinicSnack('${formatMoney(minor)} received by $_method.');
      } on ApiException catch (e) {
        if (e.isNetwork) {
          await data.enqueuePending({
            'kind': 'payment',
            'invoiceId': _invoice.id,
            'amountMinor': minor,
            'method': method,
            'idempotencyKey': key,
          });
          showClinicSnack('Offline: payment queued with a safe retry key.');
        } else {
          showClinicSnack(e.message);
        }
      }
      return;
    }
    setState(() {
      _invoice = _invoice.copyWith(paidMinor: _invoice.paidMinor + minor);
      _amount.clear();
    });
    showClinicSnack('${formatMoney(minor)} received by $_method (demo).');
  }

  /* Adjustments ---------------------------------------------------- */

  Future<void> _adjustSheet() async {
    var kind = 'credit';
    final amount = _sheetController();
    final reason = _sheetController();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final minor = _parseMinor(amount.text);
          final signed = kind == 'debit' ? minor : -minor;
          final newBalance = _invoice.balanceMinor + signed;
          return _SheetBody(
            title: 'adjust_invoice'.tr,
            children: [
              RadioGroup<String>(
                groupValue: kind,
                onChanged: (v) => setSheetState(() => kind = v ?? kind),
                child: Column(
                  children: [
                    for (final option in const [
                      ('credit', 'adjust_credit', 'adjust_credit_sub'),
                      ('write_off', 'adjust_write_off', 'adjust_write_off_sub'),
                      ('debit', 'adjust_debit', 'adjust_debit_sub'),
                    ])
                      RadioListTile<String>(
                        value: option.$1,
                        title: Text(option.$2.tr),
                        subtitle: Text(option.$3.tr),
                        contentPadding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setSheetState(() {}),
                decoration: InputDecoration(
                  labelText: 'amount_taka'.tr,
                  prefixIcon: const Icon(Icons.payments_rounded),
                ),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: reason,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'adjustment_reason'.tr,
                  prefixIcon: const Icon(Icons.edit_note_rounded),
                ),
              ),
              const SizedBox(height: Space.lg),
              _MoneyRow(
                label: 'new_balance'.tr,
                minor: newBalance,
                bold: true,
                big: true,
                color: newBalance <= 0 ? ClinicColors.green : ClinicColors.red,
              ),
              const SizedBox(height: Space.lg),
              PrimaryButton(
                label: 'adjust_invoice'.tr,
                icon: Icons.tune_rounded,
                onPressed: () async {
                  if (minor <= 0 || reason.text.trim().isEmpty) {
                    showClinicSnack('enter_amount_reason'.tr);
                    return;
                  }
                  if (kind != 'debit' && minor > _invoice.payableMinor) {
                    showClinicSnack('credit_too_large'.tr);
                    return;
                  }
                  final ok = await _saveAdjustment(
                    kind,
                    minor,
                    reason.text.trim(),
                  );
                  if (ok && sheetContext.mounted) {
                    Navigator.of(sheetContext).pop(true);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<bool> _saveAdjustment(String kind, int minor, String reason) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      if (_data.isLive) {
        await _data.repositories.addInvoiceAdjustment(
          _invoice.id,
          kind: kind,
          amountMinor: minor,
          reason: reason,
        );
        await _refreshFromServer();
        showClinicSnack('adjustment_saved'.tr);
      } else {
        final adjustment = InvoiceAdjustment(
          id: 'demo-adj-${DateTime.now().microsecondsSinceEpoch}',
          kind: kind,
          amountMinor: minor,
          reason: reason,
          createdAt: DateTime.now(),
        );
        setState(() {
          _invoice = _invoice.copyWith(
            adjustmentMinor: _invoice.adjustmentMinor + adjustment.signedMinor,
            adjustments: [..._invoice.adjustments, adjustment],
          );
        });
        showClinicSnack('demo_adjustment_saved'.tr);
      }
      return true;
    } on ApiException catch (e) {
      showClinicSnack(e.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /* Refunds -------------------------------------------------------- */

  Future<void> _refundRequestSheet() async {
    final amount = _sheetController(
      (_invoice.refundableMinor / 100).toStringAsFixed(2),
    );
    final reason = _sheetController();
    var method = 'Cash';
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final minor = _parseMinor(amount.text);
          return _SheetBody(
            title: 'request_refund'.tr,
            children: [
              _MoneyRow(
                label: 'refundable'.tr,
                minor: _invoice.refundableMinor,
                bold: true,
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setSheetState(() {}),
                decoration: InputDecoration(
                  labelText: 'amount_taka'.tr,
                  prefixIcon: const Icon(Icons.payments_rounded),
                ),
              ),
              const SizedBox(height: Space.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Method',
                  prefixIcon: Icon(Icons.account_balance_wallet_rounded),
                ),
                items: [
                  for (final (label, _) in _methods)
                    DropdownMenuItem(value: label, child: Text(label)),
                ],
                onChanged: (v) => setSheetState(() => method = v ?? method),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: reason,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'refund_reason'.tr,
                  prefixIcon: const Icon(Icons.edit_note_rounded),
                ),
              ),
              const SizedBox(height: Space.lg),
              PrimaryButton(
                label: 'request_refund'.tr,
                icon: Icons.assignment_return_rounded,
                onPressed: () async {
                  if (minor <= 0 || reason.text.trim().isEmpty) {
                    showClinicSnack('enter_amount_reason'.tr);
                    return;
                  }
                  if (minor > _invoice.refundableMinor) {
                    showClinicSnack('refund_too_large'.tr);
                    return;
                  }
                  final ok = await _saveRefundRequest(
                    minor,
                    reason.text.trim(),
                    method,
                  );
                  if (ok && sheetContext.mounted) {
                    Navigator.of(sheetContext).pop(true);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<bool> _saveRefundRequest(
    int minor,
    String reason,
    String methodLabel,
  ) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      if (_data.isLive) {
        await _data.repositories.requestRefund(
          _invoice.id,
          amountMinor: minor,
          reason: reason,
          method: switch (methodLabel) {
            'Card' => 'card',
            'Bank' => 'bank_transfer',
            'Mobile banking' => 'mobile_banking',
            _ => 'cash',
          },
        );
        await _refreshFromServer();
        showClinicSnack('refund_request_saved'.tr);
      } else {
        final refund = InvoiceRefund(
          id: 'demo-refund-${DateTime.now().microsecondsSinceEpoch}',
          amountMinor: minor,
          reason: reason,
          status: 'requested',
          requestedByUserId: _currentUserId,
          createdAt: DateTime.now(),
        );
        setState(() {
          _invoice = _invoice.copyWith(
            refundState: 'requested',
            refunds: [..._invoice.refunds, refund],
          );
        });
        showClinicSnack('demo_refund_request_saved'.tr);
      }
      return true;
    } on ApiException catch (e) {
      showClinicSnack(e.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decideRefund(InvoiceRefund refund, bool approve) async {
    if (refund.requestedByUserId == _currentUserId) {
      showClinicSnack('refund_self_blocked'.tr);
      return;
    }
    final note = _sheetController();
    final newBalance = approve
        ? _invoice.balanceMinor + refund.amountMinor
        : _invoice.balanceMinor;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'approve_refund'.tr : 'reject_refund'.tr),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MoneyRow(
              label: 'refunds'.tr,
              minor: refund.amountMinor,
              bold: true,
            ),
            _MoneyRow(
              label: 'new_balance'.tr,
              minor: newBalance,
              bold: true,
              color: newBalance <= 0 ? ClinicColors.green : ClinicColors.red,
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: note,
              maxLines: 2,
              decoration: InputDecoration(labelText: 'decision_note'.tr),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(approve ? 'approve_refund'.tr : 'reject_refund'.tr),
          ),
        ],
      ),
    );
    final noteText = note.text.trim();
    if (confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      if (_data.isLive) {
        await _data.repositories.decideRefund(
          refund.id,
          approve: approve,
          note: noteText.isEmpty ? null : noteText,
        );
        await _refreshFromServer();
        showClinicSnack(
          approve ? 'refund_approved_saved'.tr : 'refund_rejected_saved'.tr,
        );
      } else {
        setState(() {
          _invoice = _invoice.copyWith(
            paidMinor: approve
                ? _invoice.paidMinor - refund.amountMinor
                : _invoice.paidMinor,
            refundState: approve ? 'approved' : 'rejected',
            refunds: [
              for (final r in _invoice.refunds)
                if (r.id == refund.id)
                  r.copyWith(
                    status: approve ? 'approved' : 'rejected',
                    decisionNote: noteText.isEmpty ? null : noteText,
                  )
                else
                  r,
            ],
          );
        });
        showClinicSnack(
          approve
              ? 'demo_refund_approved_saved'.tr
              : 'demo_refund_rejected_saved'.tr,
        );
      }
    } on ApiException catch (e) {
      // Includes the backend self-approval 403.
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _parseMinor(String text) {
    final taka = double.tryParse(text.trim());
    if (taka == null || taka <= 0) return 0;
    return (taka * 100).round();
  }

  String _adjustmentKindLabel(String kind) => switch (kind) {
        'write_off' => 'adjust_write_off'.tr,
        'debit' => 'adjust_debit'.tr,
        _ => 'adjust_credit'.tr,
      };

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final paidOff = _invoice.balanceMinor <= 0;
    return ClinicPage(
      title: _invoice.number,
      subtitle: _invoice.patientName,
      children: [
        _InvoiceHero(invoice: _invoice),
        const SizedBox(height: Space.lg),
        PremiumCard(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(title: 'Charges'),
              const SizedBox(height: Space.md),
              for (final line in _invoice.lines)
                _MoneyRow(label: line.label, minor: line.amountMinor),
              const _DashedDivider(),
              _MoneyRow(label: 'Subtotal', minor: _invoice.subtotalMinor),
              if (_invoice.discountMinor > 0)
                _MoneyRow(label: 'Discount', minor: -_invoice.discountMinor),
              if (_invoice.taxMinor > 0)
                _MoneyRow(label: 'Tax', minor: _invoice.taxMinor),
              const _DashedDivider(),
              _MoneyRow(
                label: 'total'.tr,
                minor: _invoice.totalMinor,
                bold: true,
                big: true,
              ),
              if (_invoice.adjustmentMinor != 0) ...[
                _MoneyRow(
                  label: 'invoice_adjustments'.tr,
                  minor: _invoice.adjustmentMinor,
                ),
                _MoneyRow(
                  label: 'payable_after_adjustment'.tr,
                  minor: _invoice.payableMinor,
                  bold: true,
                  big: true,
                ),
              ],
              _MoneyRow(label: 'paid'.tr, minor: _invoice.paidMinor),
              _MoneyRow(
                label: 'balance_due'.tr,
                minor: _invoice.balanceMinor,
                bold: true,
                big: true,
                color: paidOff ? ClinicColors.green : ClinicColors.red,
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        if (_invoice.balanceMinor > 0 && _canRecordPayment) ...[
          SectionHeader(
            title: 'record_payment'.tr,
            subtitle: 'Choose a method, enter the amount received',
          ),
          const SizedBox(height: Space.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = largeText
                  ? constraints.maxWidth
                  : (constraints.maxWidth - Space.md) / 2;
              return Wrap(
                spacing: Space.md,
                runSpacing: Space.md,
                children: [
                  for (final (label, icon) in _methods)
                    SizedBox(
                      width: tileWidth,
                      child: _MethodTile(
                        label: label,
                        icon: icon,
                        selected: _method == label,
                        onTap: () => setState(() => _method = label),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: ClinicColors.ink,
            ),
            decoration: InputDecoration(
              labelText: 'amount_taka'.tr,
              hintText: (_invoice.balanceMinor / 100).toStringAsFixed(2),
              prefixIcon: const Icon(Icons.payments_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          PrimaryButton(
            label: 'record_payment'.tr,
            icon: Icons.task_alt_rounded,
            onPressed: _busy ? null : _pay,
          ),
          const SizedBox(height: Space.xl),
        ],
        _adjustmentsSection(),
        const SizedBox(height: Space.xl),
        _refundsSection(),
        const SizedBox(height: Space.xl),
        OutlinedButton.icon(
          onPressed: () => Get.to<void>(() => ReceiptScreen(invoice: _invoice)),
          icon: const Icon(Icons.receipt_long_rounded),
          label: Text('receipt'.tr),
        ),
        const SizedBox(height: Space.md),
        OutlinedButton(
          onPressed: () => Get.back<Invoice>(result: _invoice),
          child: const Text('Done'),
        ),
      ],
    );
  }

  /// Adjustments live here only: history, reason and balance effect.
  Widget _adjustmentsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: 'invoice_adjustments'.tr),
        const SizedBox(height: Space.md),
        PremiumCard(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_invoice.adjustments.isEmpty)
                Text(
                  'No adjustments yet.',
                  style: TextStyle(color: ClinicColors.slate, fontSize: 13.5),
                )
              else
                for (final adjustment in _invoice.adjustments) ...[
                  _MoneyRow(
                    label:
                        '${_adjustmentKindLabel(adjustment.kind)} · ${adjustment.reason}',
                    minor: adjustment.signedMinor,
                  ),
                ],
              const SizedBox(height: Space.md),
              if (_canAdjust && _adjustable)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _adjustSheet,
                  icon: const Icon(Icons.tune_rounded),
                  label: Text('adjust_invoice'.tr),
                )
              else
                _PermissionNote(
                  text: _adjustable
                      ? 'adjustment_locked'.tr
                      : 'Adjustments apply to issued invoices only.',
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Refunds live here only: request, approve/reject with the
  /// different-user rule, and the balance effect of approval.
  Widget _refundsSection() {
    final pending = _invoice.pendingRefund;
    final selfRequested =
        pending != null && pending.requestedByUserId == _currentUserId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'refunds'.tr,
          subtitle:
              '${'refundable'.tr}: ${formatMoney(_invoice.refundableMinor)}',
        ),
        const SizedBox(height: Space.md),
        PremiumCard(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_invoice.refunds.isEmpty)
                Text(
                  'No refunds yet.',
                  style: TextStyle(color: ClinicColors.slate, fontSize: 13.5),
                )
              else
                for (final refund in _invoice.refunds) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              formatMoney(refund.amountMinor),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: ClinicColors.ink,
                              ),
                            ),
                            Text(
                              refund.decisionNote == null ||
                                      refund.decisionNote!.isEmpty
                                  ? refund.reason
                                  : '${refund.reason} · ${refund.decisionNote}',
                              style: TextStyle(
                                color: ClinicColors.slate,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      StatusChip(
                        label: switch (refund.status) {
                          'approved' => 'refund_approved'.tr,
                          'rejected' => 'refund_rejected'.tr,
                          _ => 'refund_requested'.tr,
                        },
                        icon: Icons.assignment_return_rounded,
                        color: refund.status == 'approved'
                            ? ClinicColors.green
                            : refund.status == 'rejected'
                                ? ClinicColors.red
                                : ClinicColors.violet,
                        soft: refund.status == 'approved'
                            ? ClinicColors.greenSoft
                            : refund.status == 'rejected'
                                ? ClinicColors.redSoft
                                : ClinicColors.violetSoft,
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.md),
                ],
              if (pending != null) ...[
                if (_canApproveRefund && !selfRequested)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed:
                            _busy ? null : () => _decideRefund(pending, true),
                        icon: const Icon(Icons.task_alt_rounded),
                        label: Text(
                          'approve_refund'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(height: Space.sm),
                      OutlinedButton.icon(
                        onPressed:
                            _busy ? null : () => _decideRefund(pending, false),
                        icon: const Icon(Icons.cancel_rounded),
                        label: Text(
                          'reject_refund'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  )
                else
                  _PermissionNote(
                    text: selfRequested
                        ? 'refund_self_blocked'.tr
                        : 'refund_waiting_approver'.tr,
                  ),
                const SizedBox(height: Space.md),
              ],
              if (_canRequestRefund && _invoice.refundableMinor > 0)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _refundRequestSheet,
                  icon: const Icon(Icons.assignment_return_rounded),
                  label: Text('request_refund'.tr),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PermissionNote extends StatelessWidget {
  const _PermissionNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_rounded, size: 16, color: ClinicColors.slate),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: ClinicColors.slate, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.page,
        Space.sm,
        Space.page,
        Space.page + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: ClinicColors.ink,
              ),
            ),
            const SizedBox(height: Space.lg),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _InvoiceHero extends StatelessWidget {
  const _InvoiceHero({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final paidOff = invoice.balanceMinor <= 0;
    final fraction = invoice.payableMinor <= 0
        ? 0.0
        : (invoice.paidMinor / invoice.payableMinor).clamp(0.0, 1.0);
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
              child: Row(
                children: [
                  ProgressRing(
                    fraction: fraction,
                    center: '${(fraction * 100).round()}%',
                    caption: 'paid',
                    size: 92,
                    color: paidOff ? ClinicColors.teal : ClinicColors.amber,
                    trackColor: ClinicColors.tealSoft,
                    centerColor: ClinicColors.ink,
                    captionColor: ClinicColors.slate,
                  ),
                  const SizedBox(width: Space.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          paidOff
                              ? 'paid'.tr.toUpperCase()
                              : 'balance_due'.tr.toUpperCase(),
                          style: TextStyle(
                            color: ClinicColors.slate,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            paidOff
                                ? formatMoney(invoice.totalMinor)
                                : formatMoney(invoice.balanceMinor),
                            style: const TextStyle(
                              color: ClinicColors.ink,
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                              height: 1.05,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${'total'.tr} ${formatMoney(invoice.totalMinor)} · '
                          '${'paid'.tr} ${formatMoney(invoice.paidMinor)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ClinicColors.slate,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ],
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

class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.minor,
    this.bold = false,
    this.big = false,
    this.color,
  });

  final String label;
  final int minor;
  final bool bold;
  final bool big;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
      fontSize: big ? 16.5 : 14.5,
      color: color ?? ClinicColors.ink,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          const SizedBox(width: Space.md),
          Text(formatMoney(minor), style: style),
        ],
      ),
    );
  }
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = (constraints.maxWidth / 10).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < count; i++)
                Container(
                  width: 5,
                  height: 1.6,
                  color: ClinicColors.cardBorder,
                ),
            ],
          );
        },
      ),
    );
  }
}

class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({super.key, required this.invoice});

  final Invoice invoice;

  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  /// Live receipt payload (`GET /invoices/:id/receipt`), fetched once
  /// so the preview and the shared text use server clinic, patient
  /// and totals. Demo mode never fetches; the model is the source.
  Map<String, dynamic>? _receiptData;
  bool _fetching = false;

  ClinicData? get _data =>
      Get.isRegistered<ClinicData>() ? Get.find<ClinicData>() : null;

  bool get _isLive => _data?.isLive ?? false;

  String get _clinicName {
    final data = _data;
    if (data == null || !data.isLive) return 'Demo Care Clinic';
    final clinic = _receiptData?['clinic'];
    if (clinic is Map) {
      final facility = '${clinic['facilityName'] ?? ''}'.trim();
      if (facility.isNotEmpty) return facility;
      final org = '${clinic['organizationName'] ?? ''}'.trim();
      if (org.isNotEmpty) return org;
    }
    for (final facility in data.session.facilities) {
      if (facility.id == data.facilityId && facility.name.isNotEmpty) {
        return facility.name;
      }
    }
    return 'ClinicFlow';
  }

  DateTime get _date {
    final invoice = _receiptData?['invoice'];
    if (invoice is Map) {
      final issued = DateTime.tryParse('${invoice['issuedAt'] ?? ''}');
      if (issued != null) return issued;
    }
    return widget.invoice.createdAt ?? DateTime.now();
  }

  @override
  void initState() {
    super.initState();
    if (_isLive) _fetchReceiptData();
  }

  Future<void> _fetchReceiptData() async {
    if (_fetching || _receiptData != null) return;
    _fetching = true;
    try {
      final data = await _data!.repositories.receipt(widget.invoice.id);
      if (mounted) setState(() => _receiptData = data);
    } catch (_) {
      // Preview and share fall back to the live invoice model;
      // a later Share/Copy tap retries the fetch once more.
    } finally {
      _fetching = false;
    }
  }

  /// Share/Copy text: live receipt data when available, otherwise
  /// the invoice model (demo data, or live list data offline).
  Future<String> _shareText() async {
    final bangla = Get.locale?.languageCode == 'bn';
    if (_isLive && _receiptData == null) await _fetchReceiptData();
    final fromServer = _receiptData == null
        ? null
        : receiptShareTextFromReceiptData(_receiptData!, bangla: bangla);
    return fromServer ??
        receiptShareTextFromInvoice(
          widget.invoice,
          clinicName: _clinicName,
          date: _date,
          bangla: bangla,
        );
  }

  @override
  Widget build(BuildContext context) {
    final invoice = widget.invoice;
    final paidOff = invoice.balanceMinor <= 0;
    return ClinicPage(
      title: 'receipt_title'.tr,
      subtitle: invoice.number,
      children: [
        // Thermal receipt: white paper, dashed rules, zigzag tear edge.
        Container(
          decoration: BoxDecoration(
            boxShadow: softShadow(0.14),
            borderRadius: BorderRadius.circular(Radii.card),
          ),
          child: ClipPath(
            clipper: const _ReceiptClipper(),
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(
                Space.xl,
                Space.xl,
                Space.xl,
                Space.xxl + Space.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandMark(size: 52, onDark: false)),
                  const SizedBox(height: Space.md),
                  Text(
                    _clinicName,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: ClinicColors.navy,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    '${'receipt_title'.tr} ${invoice.number} · '
                    '${shareDateLabel(_date)}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const _DashedDivider(),
                  Row(
                    children: [
                      const Icon(
                        Icons.person_rounded,
                        size: 18,
                        color: ClinicColors.tealDark,
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          invoice.patientName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ClinicColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.md),
                  for (final line in invoice.lines)
                    _MoneyRow(label: line.label, minor: line.amountMinor),
                  const _DashedDivider(),
                  if (invoice.discountMinor > 0 || invoice.taxMinor > 0)
                    _MoneyRow(
                      label: 'Subtotal',
                      minor: invoice.subtotalMinor,
                    ),
                  if (invoice.discountMinor > 0)
                    _MoneyRow(
                      label: 'Discount',
                      minor: -invoice.discountMinor,
                    ),
                  if (invoice.taxMinor > 0)
                    _MoneyRow(label: 'Tax', minor: invoice.taxMinor),
                  _MoneyRow(
                    label: 'total'.tr,
                    minor: invoice.totalMinor,
                    bold: true,
                    big: true,
                  ),
                  if (invoice.adjustmentMinor != 0) ...[
                    _MoneyRow(
                      label: 'invoice_adjustments'.tr,
                      minor: invoice.adjustmentMinor,
                    ),
                    _MoneyRow(
                      label: 'payable_after_adjustment'.tr,
                      minor: invoice.payableMinor,
                      bold: true,
                      big: true,
                    ),
                  ],
                  _MoneyRow(label: 'paid'.tr, minor: invoice.paidMinor),
                  _MoneyRow(
                    label: 'balance_due'.tr,
                    minor: invoice.balanceMinor,
                    bold: true,
                    big: true,
                    color: paidOff ? ClinicColors.green : ClinicColors.red,
                  ),
                  const SizedBox(height: Space.xl),
                  Center(
                    child: Transform.rotate(
                      angle: -0.08,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: paidOff
                                ? ClinicColors.green
                                : ClinicColors.amber,
                            width: 2.6,
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: (paidOff
                                      ? ClinicColors.green
                                      : ClinicColors.amber)
                                  .withValues(alpha: 0.55),
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                paidOff
                                    ? Icons.task_alt_rounded
                                    : Icons.schedule_rounded,
                                size: 20,
                                color: paidOff
                                    ? ClinicColors.green
                                    : ClinicColors.amber,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  paidOff ? 'PAID' : 'BALANCE DUE',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: paidOff
                                        ? ClinicColors.green
                                        : ClinicColors.amber,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  const Text(
                    'Thank you. Please keep this receipt.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ClinicColors.slate),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        // The receipt screen is the one owner of receipt sharing:
        // a text summary via Share, with Copy as the fallback.
        ShareCopyButtons(
          subject: '${'receipt_title'.tr} ${invoice.number}',
          textProvider: _shareText,
        ),
      ],
    );
  }
}

/// Zigzag tear-off bottom edge for the thermal receipt.
class _ReceiptClipper extends CustomClipper<Path> {
  const _ReceiptClipper();

  @override
  Path getClip(Size size) {
    const tooth = 14.0;
    const depth = 9.0;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - depth);
    var x = size.width;
    var up = true;
    while (x > 0) {
      x = (x - tooth).clamp(0, size.width);
      path.lineTo(x, up ? size.height : size.height - depth);
      up = !up;
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _MoneyHero extends StatelessWidget {
  const _MoneyHero({
    required this.revenue,
    required this.outstanding,
    required this.invoiceCount,
  });

  final int revenue;
  final int outstanding;
  final int invoiceCount;

  @override
  Widget build(BuildContext context) {
    final total = revenue + outstanding;
    final fraction = total == 0 ? 0.0 : revenue / total;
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
                    children: [
                      ProgressRing(
                        fraction: fraction,
                        center: '${(fraction * 100).round()}%',
                        caption: 'collected',
                        size: 96,
                        color: ClinicColors.teal,
                        trackColor: ClinicColors.tealSoft,
                        centerColor: ClinicColors.ink,
                        captionColor: ClinicColors.slate,
                      ),
                      const SizedBox(width: Space.xl),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'collected'.tr.toUpperCase(),
                              style: TextStyle(
                                color: ClinicColors.slate,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                formatMoney(revenue),
                                style: const TextStyle(
                                  color: ClinicColors.ink,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8,
                                  height: 1.05,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${'outstanding'.tr} ${formatMoney(outstanding)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ClinicColors.slate,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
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
                      _HeroPill(
                        icon: Icons.receipt_long_rounded,
                        label: '$invoiceCount invoices',
                      ),
                      _HeroPill(
                        icon: Icons.verified_rounded,
                        label: 'Traceable payments',
                        amber: true,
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

class _HeroPill extends StatelessWidget {
  const _HeroPill({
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

class _BalanceBar extends StatelessWidget {
  const _BalanceBar({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final fraction = invoice.payableMinor <= 0
        ? 0.0
        : (invoice.paidMinor / invoice.payableMinor).clamp(0.0, 1.0);
    return Semantics(
      label: '${(fraction * 100).round()} percent paid',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 10,
              backgroundColor: ClinicColors.surface,
              valueColor: AlwaysStoppedAnimation(
                fraction >= 1 ? ClinicColors.green : ClinicColors.teal,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '${(fraction * 100).round()}% paid',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: fraction >= 1
                      ? ClinicColors.green
                      : ClinicColors.tealDark,
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  '${formatMoney(invoice.paidMinor)} of ${formatMoney(invoice.payableMinor)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: ClinicColors.slate,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 68),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: Space.md,
            ),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              color: selected ? null : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? Colors.transparent : ClinicColors.cardBorder,
              ),
              boxShadow: selected ? softShadow(0.16) : softShadow(0.03),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.14)
                        : ClinicColors.tealSoft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    icon,
                    size: 21,
                    color: selected ? ClinicColors.mint : ClinicColors.tealDark,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      height: 1.25,
                      color: selected ? Colors.white : ClinicColors.ink,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
