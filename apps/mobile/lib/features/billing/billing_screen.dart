import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/repositories/api_repositories.dart';
import '../../core/repositories/repositories.dart';
import '../../core/session/clinic_data.dart';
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
    if (invoice.refundState == 'requested') {
      return const StatusChip(
        label: 'Refund requested',
        icon: Icons.assignment_return_rounded,
        color: ClinicColors.violet,
        soft: ClinicColors.violetSoft,
      );
    }
    if (invoice.balanceMinor <= 0) {
      return const StatusChip(
        label: 'Paid',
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
      if (!Get.find<ShellController>()
          .canAny(['billing.create', 'payments.record'])) {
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
      (sum, i) => sum + i.balanceMinor,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'billing'.tr,
          subtitle: 'Server-calculated totals · traceable payments',
        ),
        const SizedBox(height: Space.lg),
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: Get.find<ClinicData>().isLive
                    ? 'Collected'
                    : 'Collected (demo list)',
                value: formatMoney(revenue),
                icon: Icons.payments_rounded,
                accent: ClinicColors.green,
                soft: ClinicColors.greenSoft,
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: MetricCard(
                label: 'outstanding'.tr,
                value: formatMoney(outstanding),
                icon: Icons.account_balance_wallet_rounded,
                accent: ClinicColors.red,
                soft: ClinicColors.redSoft,
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        for (final invoice in _invoices) ...[
          PremiumCard(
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            invoice.number,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: ClinicColors.ink,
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
                    _chip(invoice),
                  ],
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total ${formatMoney(invoice.totalMinor)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Text(
                      invoice.balanceMinor <= 0
                          ? 'No balance'
                          : 'Balance ${formatMoney(invoice.balanceMinor)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: invoice.balanceMinor <= 0
                            ? ClinicColors.green
                            : ClinicColors.red,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
        ],
      ],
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

  static const _methods = [
    ('Cash', Icons.payments_rounded),
    ('Card', Icons.credit_card_rounded),
    ('Bank', Icons.account_balance_rounded),
    ('Mobile banking', Icons.phone_android_rounded),
  ];

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    final taka = double.tryParse(_amount.text.trim());
    if (taka == null || taka <= 0) {
      showClinicSnack('Enter a payment amount.');
      return;
    }
    final minor = (taka * 100).round();
    final data = Get.find<ClinicData>();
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
        await data.refreshInvoices();
        final updated =
            data.invoices.where((i) => i.id == _invoice.id).firstOrNull;
        if (mounted && updated != null) {
          setState(() {
            _invoice = updated;
            _amount.clear();
          });
        }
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

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: _invoice.number,
      subtitle: _invoice.patientName,
      children: [
        PremiumCard(
          child: Column(
            children: [
              for (final line in _invoice.lines)
                _MoneyRow(label: line.label, minor: line.amountMinor),
              const Divider(height: Space.xl),
              _MoneyRow(label: 'Subtotal', minor: _invoice.subtotalMinor),
              if (_invoice.discountMinor > 0)
                _MoneyRow(label: 'Discount', minor: -_invoice.discountMinor),
              if (_invoice.taxMinor > 0)
                _MoneyRow(label: 'Tax', minor: _invoice.taxMinor),
              const Divider(height: Space.xl),
              _MoneyRow(label: 'Total', minor: _invoice.totalMinor, bold: true),
              _MoneyRow(label: 'Paid', minor: _invoice.paidMinor),
              _MoneyRow(
                label: 'Balance due',
                minor: _invoice.balanceMinor,
                bold: true,
                color: _invoice.balanceMinor <= 0
                    ? ClinicColors.green
                    : ClinicColors.red,
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        if (_invoice.balanceMinor > 0) ...[
          const SectionHeader(title: 'Record payment'),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final (label, icon) in _methods)
                ChoiceChip(
                  avatar: Icon(icon, size: 17),
                  label: Text(label),
                  selected: _method == label,
                  onSelected: (_) => setState(() => _method = label),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount (৳)',
              hintText: (_invoice.balanceMinor / 100).toStringAsFixed(2),
              prefixIcon: const Icon(Icons.payments_rounded),
            ),
          ),
          const SizedBox(height: Space.lg),
          PrimaryButton(
            label: 'Record payment',
            icon: Icons.task_alt_rounded,
            onPressed: _pay,
          ),
          const SizedBox(height: Space.md),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    Get.to<void>(() => ReceiptScreen(invoice: _invoice)),
                icon: const Icon(Icons.receipt_long_rounded),
                label: const Text('Receipt'),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final data = Get.find<ClinicData>();
                  if (data.isLive && _invoice.refundState != 'requested') {
                    try {
                      await data.repositories.requestRefund(
                        _invoice.id,
                        amountMinor: _invoice.paidMinor,
                        reason: 'Refund requested from app',
                      );
                      await data.refreshInvoices();
                      if (mounted) {
                        setState(() {
                          _invoice =
                              _invoice.copyWith(refundState: 'requested');
                        });
                      }
                      showClinicSnack(
                          'Refund requested. Approval is traceable.',);
                    } on ApiException catch (e) {
                      showClinicSnack(e.message);
                    }
                    return;
                  }
                  if (_invoice.refundState == 'requested') {
                    setState(() {
                      _invoice = _invoice.copyWith(refundState: 'approved');
                    });
                    showClinicSnack(
                      'Refund approved with traceable entry (demo).',
                    );
                  } else {
                    setState(() {
                      _invoice = _invoice.copyWith(refundState: 'requested');
                    });
                    showClinicSnack('Refund requested (demo).');
                  }
                },
                icon: const Icon(Icons.assignment_return_rounded),
                label: Text(
                  _invoice.refundState == 'requested'
                      ? 'Approve refund'
                      : _invoice.refundState == 'approved'
                          ? 'Refund approved'
                          : 'Request refund',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        OutlinedButton(
          onPressed: () => Get.back<Invoice>(result: _invoice),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.minor,
    this.bold = false,
    this.color,
  });

  final String label;
  final int minor;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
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
          Text(formatMoney(minor), style: style),
        ],
      ),
    );
  }
}

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'Receipt',
      subtitle: invoice.number,
      children: [
        Container(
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
              const Center(child: BrandMark(size: 48, onDark: false)),
              const SizedBox(height: Space.md),
              const Text(
                'Demo Care Clinic',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.navy,
                ),
              ),
              Text(
                'Receipt ${invoice.number}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: Space.lg),
              const Divider(),
              const SizedBox(height: Space.md),
              Text(
                invoice.patientName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: Space.md),
              for (final line in invoice.lines)
                _MoneyRow(label: line.label, minor: line.amountMinor),
              const Divider(height: Space.xl),
              _MoneyRow(label: 'Total', minor: invoice.totalMinor, bold: true),
              _MoneyRow(label: 'Paid', minor: invoice.paidMinor),
              _MoneyRow(
                label: 'Balance',
                minor: invoice.balanceMinor,
                bold: true,
              ),
              const SizedBox(height: Space.xl),
              const Text(
                'Thank you. Please keep this receipt.',
                textAlign: TextAlign.center,
                style: TextStyle(color: ClinicColors.slate),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    showClinicSnack('Receipt data is ready to print/share.'),
                icon: const Icon(Icons.print_rounded),
                label: const Text('Print'),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showClinicSnack('Receipt ready to share.'),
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
