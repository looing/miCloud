import 'dart:async';

import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OrdersView extends ConsumerStatefulWidget {
  const OrdersView({super.key});
  @override
  ConsumerState<OrdersView> createState() => _OrdersState();
}

class _OrdersState extends ConsumerState<OrdersView> {
  final _orders = <PanelBought>[];
  int _page = 1;
  bool _busy = false;
  bool _more = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await ref.read(accountProvider.notifier).orders(_page);
      if (!mounted) return;
      final ids = _orders.map((o) => o.id).toSet();
      _orders.addAll(page.where((o) => ids.add(o.id)));
      _page++;
      _more = page.length == 20;
    } catch (e) {
      if (mounted) _error = userFacingErrorMessage(e, context.appLocalizations);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _order(PanelBought order) {
    final l = context.appLocalizations;
    final status = switch (order.status) {
      'using' => l.orderActive,
      'refund' => l.orderRefund,
      'no_use' => l.orderUnused,
      'unpaid' => l.orderPending,
      'invalid' => l.orderExpired,
      _ => order.status,
    };
    final date = order.datetime?.toLocal().toString().split('.').first ?? '';
    return ListItem(
      title: Text(order.shopName),
      subtitle: Text('#${order.id} · $status\n$date'),
      trailing: Text('¥ ${order.price.toStringAsFixed(2)}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      title: l.accountOrders,
      body: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          16,
          context.sectionsTopPadding,
          16,
          20 + context.bottomInset,
        ),
        itemCount: _orders.length + 1,
        itemBuilder: (context, index) {
          if (index < _orders.length) return _order(_orders[index]);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              spacing: 12,
              children: [
                if (_busy) const ActivityIndicator(),
                if (_error != null) Text(_error!),
                if (_more && !_busy)
                  OutlinedButton(
                    onPressed: _load,
                    child: Text(_error == null ? l.accountMore : l.retry),
                  ),
                if (!_more && _orders.isEmpty) Text(l.accountEmpty),
              ],
            ),
          );
        },
      ),
    );
  }
}

class PasswordView extends ConsumerStatefulWidget {
  const PasswordView({super.key});
  @override
  ConsumerState<PasswordView> createState() => _PasswordState();
}

class _PasswordState extends ConsumerState<PasswordView> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final l = context.appLocalizations;
    if (_old.text.isEmpty ||
        _new.text.length < 8 ||
        _new.text.length > 64 ||
        _new.text != _repeat.text) {
      setState(() => _error = l.accountInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(accountProvider.notifier)
          .changePassword(_old.text, _new.text);
      dialogs.showBanner(l.accountChanged, level: BannerLevel.success);
    } catch (e) {
      if (mounted) _error = userFacingErrorMessage(e, l);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, TextEditingController controller) => FormRow(
    title: label,
    trailing: FormRowSecretTextField(controller: controller),
  );
  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      title: l.accountChange,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          context.sectionsTopPadding,
          16,
          20 + context.bottomInset,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                spacing: 16,
                children: [
                  ErrorBanner(message: _error),
                  generateSection(
                    items: [
                      _field(l.accountOld, _old),
                      _field(l.accountNew, _new),
                      _field(l.accountRepeat, _repeat),
                    ],
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: _busy ? const ActivityIndicator() : Text(l.confirm),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
