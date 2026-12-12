import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/gps/nearest_driver_dispatch_engine.dart';
import '../../core/integrations/bank_directory_service.dart';
import '../../core/integrations/cloud_orders_service.dart';
import '../../core/network/public_json_api.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/security_and_barcode_utils.dart';
import 'ghst_button_icon.dart';
import 'vietqr_bank_payment_panel.dart';

/// Payment target covered by a simulated per-order QR code.
enum SimulatedQrScope {
  freight('Cước vận chuyển'),
  cod('Thu hộ COD'),
  bundle('Trọn gói Cước + COD');

  const SimulatedQrScope(this.label);

  final String label;
}

/// In-memory & SharedPreferences persistence for simulated order QR receipts so
/// preview/offline/test environments retain settled status immediately.
class SimulatedOrderQrLocalStore {
  SimulatedOrderQrLocalStore._();

  static const _prefsKey = 'ghst_sim_order_qr_receipts_v1';
  static final Map<String, List<Map<String, dynamic>>> _memory = {};
  static bool _loaded = false;

  static void clearForTesting() {
    _memory.clear();
    _loaded = false;
  }

  static Future<void> hydrateFromPrefs() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          if (entry.value is List) {
            _memory['${entry.key}'] = (entry.value as List)
                .whereType<Map>()
                .map((r) => Map<String, dynamic>.from(r))
                .toList();
          }
        }
      }
    } catch (_) {}
  }

  static List<Map<String, dynamic>> receiptsFor(
    String orderId, [
    Map<String, dynamic>? order,
  ]) {
    final merged = <String, Map<String, dynamic>>{};
    final remote = order?['simulated_qr_receipts'];
    if (remote is List) {
      for (final row in remote.whereType<Map>()) {
        final copy = Map<String, dynamic>.from(row);
        final key = '${copy['tx_reference'] ?? copy['id'] ?? merged.length}';
        merged[key] = copy;
      }
    }
    if (order?['simulated_qr_receipt'] is Map) {
      final single = Map<String, dynamic>.from(
        order!['simulated_qr_receipt'] as Map,
      );
      final key = '${single['tx_reference'] ?? single['id'] ?? 'single'}';
      merged[key] = single;
    }
    for (final local in _memory[orderId] ?? const <Map<String, dynamic>>[]) {
      final key = '${local['tx_reference'] ?? local['id'] ?? merged.length}';
      merged[key] = local;
    }
    return merged.values.toList(growable: false);
  }

  static Future<void> recordReceipt(
    String orderId,
    Map<String, dynamic> receipt,
  ) async {
    final list = _memory.putIfAbsent(orderId, () => []);
    final txRef = '${receipt['tx_reference'] ?? ''}';
    list.removeWhere((r) => '${r['tx_reference'] ?? ''}' == txRef);
    list.add(Map<String, dynamic>.from(receipt));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_memory));
    } catch (_) {}
  }
}

/// Deterministic specification of the simulated VietQR payload and split/bundle
/// settlement state for a specific cloud shipping order.
class SimulatedOrderQrSpec {
  SimulatedOrderQrSpec._({
    required this.orderId,
    required this.shortOrderCode,
    required this.financials,
    required this.freightSettled,
    required this.codSettled,
    required this.receipts,
  });

  final String orderId;
  final String shortOrderCode;
  final DriverOrderFinancialBreakdown financials;
  final bool freightSettled;
  final bool codSettled;
  final List<Map<String, dynamic>> receipts;

  factory SimulatedOrderQrSpec.fromOrder(Map<String, dynamic> order) {
    final orderId = '${order['id'] ?? order['tracking_code'] ?? 'order'}';
    final rawCode = '${order['tracking_code'] ?? orderId}'
        .replaceAll('#', '')
        .replaceAll(RegExp(r'[^a-zA-Z0-9-]'), '')
        .toUpperCase();
    final shortCode = rawCode.length > 14 ? rawCode.substring(0, 14) : rawCode;
    final fin = analyzeDriverOrderFinancials(order);
    final receipts = SimulatedOrderQrLocalStore.receiptsFor(orderId, order);

    final serverFreightPaid =
        '${order['payment_status'] ?? 'UNPAID'}' == 'PAID' ||
        ((order['cash_collected_fee'] as num? ?? 0) > 0) ||
        receipts.any((r) => r['scope'] == 'freight' || r['scope'] == 'bundle');
    final serverCodPaid =
        fin.codAmount > 0 &&
        (((order['cash_collected_cod'] as num? ?? 0) >= fin.codAmount) ||
            receipts.any((r) => r['scope'] == 'cod' || r['scope'] == 'bundle'));

    return SimulatedOrderQrSpec._(
      orderId: orderId,
      shortOrderCode: shortCode.isEmpty ? 'GHST' : shortCode,
      financials: fin,
      freightSettled: fin.payableShippingFee <= 0 || serverFreightPaid,
      codSettled: fin.codAmount <= 0 || serverCodPaid,
      receipts: receipts,
    );
  }

  int get payableFreightVnd => financials.payableShippingFee;
  int get codAmountVnd => financials.codAmount;

  List<SimulatedQrScope> get availableScopes => [
    if (payableFreightVnd > 0 && codAmountVnd > 0) SimulatedQrScope.bundle,
    if (payableFreightVnd > 0) SimulatedQrScope.freight,
    if (codAmountVnd > 0) SimulatedQrScope.cod,
    if (payableFreightVnd <= 0 && codAmountVnd <= 0) SimulatedQrScope.freight,
  ];

  SimulatedQrScope get defaultScope {
    if (!freightSettled &&
        !codSettled &&
        payableFreightVnd > 0 &&
        codAmountVnd > 0) {
      return SimulatedQrScope.bundle;
    }
    if (!freightSettled && payableFreightVnd > 0) {
      return SimulatedQrScope.freight;
    }
    if (!codSettled && codAmountVnd > 0) {
      return SimulatedQrScope.cod;
    }
    return availableScopes.first;
  }

  int amountForScope(SimulatedQrScope scope) => switch (scope) {
    SimulatedQrScope.freight => payableFreightVnd,
    SimulatedQrScope.cod => codAmountVnd,
    SimulatedQrScope.bundle =>
      (freightSettled ? 0 : payableFreightVnd) +
                  (codSettled ? 0 : codAmountVnd) >
              0
          ? (freightSettled ? 0 : payableFreightVnd) +
                (codSettled ? 0 : codAmountVnd)
          : payableFreightVnd + codAmountVnd,
  };

  bool isScopeSettled(SimulatedQrScope scope) => switch (scope) {
    SimulatedQrScope.freight => freightSettled,
    SimulatedQrScope.cod => codSettled,
    SimulatedQrScope.bundle => freightSettled && codSettled,
  };

  String payerGuidanceForScope(SimulatedQrScope scope) => switch (scope) {
    SimulatedQrScope.freight =>
      financials.freightMode.isPrepaid
          ? 'Người gửi quét trả trước'
          : 'Người nhận quét cước tại điểm giao [B]',
    SimulatedQrScope.cod => 'Người nhận quét COD tại điểm giao [B]',
    SimulatedQrScope.bundle =>
      financials.freightMode.isPrepaid
          ? 'Thanh toán gộp Cước + Thu hộ COD'
          : 'Người nhận quét gộp Cước trả sau + COD tại [B]',
  };

  String transferMemo(SimulatedQrScope scope) {
    final suffix = switch (scope) {
      SimulatedQrScope.freight => 'CUOC',
      SimulatedQrScope.cod => 'COD',
      SimulatedQrScope.bundle => 'FULL',
    };
    return 'GHST SIM $shortOrderCode $suffix';
  }

  String txReference(SimulatedQrScope scope) =>
      'SIM-QR-$shortOrderCode-${scope.name.toUpperCase()}';

  String buildEmvQrPayload({
    required SimulatedQrScope scope,
    String bankBin = '970436',
    String accountNumber = '0071000889',
  }) {
    final amount = amountForScope(scope);
    return SecurityAndBarcodeUtils.generateEmvVietQrPayload(
      orderCode: transferMemo(scope),
      amountVnd: amount > 0 ? amount.toDouble() : 1000.0,
      bankBin: bankBin,
      accountNumber: accountNumber,
    );
  }
}

/// Interactive simulated per-order VietQR payment card + instant scan confirmation.
/// Makes zero HTTP calls inside [initState] so embedded screens remain fast and
/// deterministic under widget tests.
class OrderSimulatedQrPaymentCard extends StatefulWidget {
  const OrderSimulatedQrPaymentCard({
    super.key,
    required this.service,
    required this.order,
    this.compact = false,
    this.inDialog = false,
    this.onOrderPaid,
  });

  final CloudOrdersService service;
  final Map<String, dynamic> order;
  final bool compact;
  final bool inDialog;
  final ValueChanged<Map<String, dynamic>>? onOrderPaid;

  @override
  State<OrderSimulatedQrPaymentCard> createState() =>
      _OrderSimulatedQrPaymentCardState();
}

class _OrderSimulatedQrPaymentCardState
    extends State<OrderSimulatedQrPaymentCard> {
  late Map<String, dynamic> _localOrder = Map<String, dynamic>.from(
    widget.order,
  );
  late SimulatedQrScope _scope = SimulatedOrderQrSpec.fromOrder(_localOrder)
      .defaultScope;
  String _selectedBankBin =
      VietQrBankPaymentPanel.defaultVietnamBanks.first.bin;
  bool _submitting = false;
  String? _statusNote;

  @override
  void didUpdateWidget(covariant OrderSimulatedQrPaymentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.order['id'] != oldWidget.order['id'] ||
        widget.order['payment_status'] != oldWidget.order['payment_status'] ||
        widget.order['cash_collected_cod'] !=
            oldWidget.order['cash_collected_cod']) {
      _localOrder = Map<String, dynamic>.from(widget.order);
      final spec = SimulatedOrderQrSpec.fromOrder(_localOrder);
      if (!spec.availableScopes.contains(_scope)) {
        _scope = spec.defaultScope;
      }
    }
  }

  DirectoryBank get _selectedBank =>
      VietQrBankPaymentPanel.defaultVietnamBanks.firstWhere(
        (b) => b.bin == _selectedBankBin,
        orElse: () => VietQrBankPaymentPanel.defaultVietnamBanks.first,
      );

  Future<void> _confirmSimulatedScan(SimulatedOrderQrSpec spec) async {
    if (_submitting) return;
    final amount = spec.amountForScope(_scope);
    if (amount <= 0 || spec.isScopeSettled(_scope)) return;
    final bank = _selectedBank;
    final txRef = spec.txReference(_scope);
    final payload = spec.buildEmvQrPayload(
      scope: _scope,
      bankBin: bank.bin,
      accountNumber: '0071000889',
    );

    setState(() {
      _submitting = true;
      _statusNote = null;
    });

    Map<String, dynamic> receipt = {
      'id': txRef,
      'order_id': spec.orderId,
      'scope': _scope.name,
      'amount': amount,
      'bank_bin': bank.bin,
      'bank_short_name': bank.shortName,
      'tx_reference': txRef,
      'qr_payload': payload,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    Map<String, dynamic>? backendRes;

    try {
      backendRes = await widget.service.simulatedOrderQrPay('confirm', {
        'order_id': spec.orderId,
        'tracking_code': '${_localOrder['tracking_code'] ?? ''}',
        'scope': _scope.name,
        'amount': amount,
        'bank_bin': bank.bin,
        'bank_short_name': bank.shortName,
        'tx_reference': txRef,
        'qr_payload': payload,
      });
      if (backendRes['receipt'] is Map) {
        receipt = Map<String, dynamic>.from(backendRes['receipt'] as Map);
      }
    } on PublicApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _statusNote = e.message;
        });
        return;
      }
      // Graceful simulated local settlement when RPC is unavailable/offline.
    } catch (_) {}

    await SimulatedOrderQrLocalStore.recordReceipt(spec.orderId, receipt);
    final updatedReceipts = SimulatedOrderQrLocalStore.receiptsFor(
      spec.orderId,
      _localOrder,
    );

    final patch = <String, dynamic>{
      'simulated_qr_receipts': updatedReceipts,
      'simulated_qr_receipt': receipt,
    };
    if ((_scope == SimulatedQrScope.freight ||
            _scope == SimulatedQrScope.bundle) &&
        ((_localOrder['cash_collected_fee'] as num? ?? 0) <= 0)) {
      patch['payment_status'] = '${backendRes?['payment_status'] ?? 'PAID'}';
    }
    if ((_scope == SimulatedQrScope.cod || _scope == SimulatedQrScope.bundle) &&
        spec.codAmountVnd > 0) {
      patch['cash_collected_cod'] =
          backendRes?['cash_collected_cod'] ?? spec.codAmountVnd;
      patch['cash_collected_at'] =
          _localOrder['cash_collected_at'] ?? receipt['created_at'];
    }

    if (!mounted) return;
    setState(() {
      _localOrder.addAll(patch);
      _submitting = false;
      _statusNote =
          'Đã ghi nhận giao dịch QR giả lập ${receipt['tx_reference']}';
    });
    widget.onOrderPaid?.call(patch);
  }

  void _copy(String value, String label) {
    unawaited(
      Clipboard.setData(ClipboardData(text: value)).catchError((Object _) {}),
    );
    if (!mounted) return;
    setState(() => _statusNote = 'Đã sao chép $label');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GhstThemeTokens.of(context);
    final spec = SimulatedOrderQrSpec.fromOrder(_localOrder);
    if (!spec.availableScopes.contains(_scope)) {
      _scope = spec.defaultScope;
    }
    final bank = _selectedBank;
    final amount = spec.amountForScope(_scope);
    final scopeSettled = spec.isScopeSettled(_scope);
    final memo = spec.transferMemo(_scope);
    final txRef = spec.txReference(_scope);
    final qrPayload = spec.buildEmvQrPayload(
      scope: _scope,
      bankBin: bank.bin,
      accountNumber: '0071000889',
    );
    final latestReceipt = spec.receipts.isNotEmpty ? spec.receipts.last : null;

    final qrPanel = Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.borderStrong),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          QrMatrixPainterWidget(
            key: ValueKey('order-sim-qr-matrix-${spec.orderId}'),
            payload: qrPayload,
            size: widget.compact && !widget.inDialog ? 132 : 156,
          ),
          const SizedBox(height: 6),
          Text(
            'VietQR Giả lập · ${spec.shortOrderCode}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: tokens.ink,
            ),
          ),
          Text(
            'NAPAS 247 · Sandbox EMVCo',
            style: TextStyle(fontSize: 10.5, color: tokens.inkMuted),
          ),
        ],
      ),
    );

    final controlsColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in spec.availableScopes)
              ChoiceChip(
                key: ValueKey('sim-qr-scope-${opt.name}'),
                visualDensity: VisualDensity.compact,
                label: Text(opt.label),
                selected: _scope == opt,
                onSelected: (_) => setState(() => _scope = opt),
              ),
          ],
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('sim-qr-bank-$_selectedBankBin'),
          initialValue: _selectedBankBin,
          isExpanded: true,
          icon: const GhstButtonIcon.glyph(GhstActionKind.down, size: 18),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'Ngân hàng mô phỏng quét QR',
            border: OutlineInputBorder(),
          ),
          items: VietQrBankPaymentPanel.defaultVietnamBanks
              .map(
                (b) => DropdownMenuItem<String>(
                  value: b.bin,
                  child: Text(
                    '${b.shortName} · ${b.code}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _submitting
              ? null
              : (val) {
                  if (val != null) setState(() => _selectedBankBin = val);
                },
        ),
        const SizedBox(height: 8),
        _detailLine(
          tokens: tokens,
          label: 'Đối tượng thanh toán',
          value: spec.payerGuidanceForScope(_scope),
        ),
        _detailLine(
          tokens: tokens,
          label: 'Số tiền mã QR',
          value: CurrencyFormatter.formatVnd(amount.toDouble()),
          bold: true,
          onCopy: () => _copy('$amount', 'số tiền'),
        ),
        _detailLine(
          tokens: tokens,
          label: 'Nội dung chuyển khoản',
          value: memo,
          bold: true,
          onCopy: () => _copy(memo, 'nội dung QR'),
        ),
        _detailLine(
          tokens: tokens,
          label: 'Tài khoản nhận GHST',
          value: 'Vietcombank · 0071000889',
          onCopy: () => _copy('0071000889', 'số tài khoản'),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.cardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scopeSettled ? tokens.emerald.border : tokens.borderStrong,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GhstButtonIcon(
                    Icons.qr_code_2_rounded,
                    size: 20,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'QR Thanh toán giả lập · ${spec.shortOrderCode}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scopeSettled ? tokens.emerald.fill : tokens.amber.fill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: scopeSettled
                        ? tokens.emerald.border
                        : tokens.amber.border,
                  ),
                ),
                child: Text(
                  scopeSettled ? 'Đã tất toán QR' : 'Chờ quét giả lập',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: scopeSettled
                        ? tokens.emerald.foreground
                        : tokens.amber.foreground,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 420) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    qrPanel,
                    const SizedBox(width: 14),
                    Expanded(child: controlsColumn),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: qrPanel),
                  const SizedBox(height: 12),
                  controlsColumn,
                ],
              );
            },
          ),
          if (scopeSettled) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('sim-qr-paid-receipt-banner'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.emerald.fill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tokens.emerald.border),
              ),
              child: Row(
                children: [
                  GhstButtonIcon(
                    Icons.verified_rounded,
                    size: 18,
                    color: tokens.emerald.icon,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đã tất toán QR giả lập · Mã GD: ${latestReceipt?['tx_reference'] ?? txRef}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.emerald.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_statusNote != null && !scopeSettled) ...[
            const SizedBox(height: 8),
            Text(
              _statusNote!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.sapphire.foreground,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!scopeSettled && amount > 0)
                FilledButton.icon(
                  key: const ValueKey('sim-qr-confirm-pay-btn'),
                  onPressed: _submitting
                      ? null
                      : () => _confirmSimulatedScan(spec),
                  icon: const GhstButtonIcon(
                    Icons.qr_code_scanner_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _submitting
                        ? 'Đang xử lý QR...'
                        : 'Giả lập quét & Thanh toán ngay',
                  ),
                ),
              if (!widget.inDialog)
                OutlinedButton.icon(
                  key: const ValueKey('sim-qr-expand-btn'),
                  onPressed: () => showSimulatedOrderPaymentQrDialog(
                    context,
                    service: widget.service,
                    order: _localOrder,
                    onOrderPaid: (patch) {
                      if (!mounted) return;
                      setState(() => _localOrder.addAll(patch));
                      widget.onOrderPaid?.call(patch);
                    },
                  ),
                  icon: const GhstButtonIcon(
                    Icons.open_in_full_rounded,
                    size: 16,
                  ),
                  label: const Text('Phóng to QR'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detailLine({
    required GhstThemeTokens tokens,
    required String label,
    required String value,
    bool bold = false,
    VoidCallback? onCopy,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                ),
                SelectableText(
                  value,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.ink,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (onCopy != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              tooltip: 'Sao chép $label',
              onPressed: onCopy,
              icon: GhstButtonIcon(
                Icons.copy_outlined,
                size: 15,
                color: tokens.primary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens a modal dialog showcasing the simulated payment QR for an order.
Future<bool?> showSimulatedOrderPaymentQrDialog(
  BuildContext context, {
  required CloudOrdersService service,
  required Map<String, dynamic> order,
  ValueChanged<Map<String, dynamic>>? onOrderPaid,
}) {
  var paidInDialog = false;
  return showDialog<bool>(
    context: context,
    builder: (dialogCtx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderSimulatedQrPaymentCard(
                service: service,
                order: order,
                inDialog: true,
                onOrderPaid: (patch) {
                  paidInDialog = true;
                  onOrderPaid?.call(patch);
                },
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(dialogCtx).pop(paidInDialog),
                  icon: const GhstButtonIcon.glyph(
                    GhstActionKind.close,
                    size: 16,
                  ),
                  label: const Text('Đóng'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
