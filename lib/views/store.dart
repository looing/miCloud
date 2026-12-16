import 'dart:async';

import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 商店：展示 panel 套餐，手动刷新；点套餐选周期后钱包下单。
class StoreView extends ConsumerStatefulWidget {
  const StoreView({super.key});

  @override
  ConsumerState<StoreView> createState() => _StoreViewState();
}

class _StoreViewState extends ConsumerState<StoreView> {
  bool _loading = true;
  String? _error;
  List<PanelShopCover> _covers = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final covers = await ref.read(accountProvider.notifier).fetchShopCovers();
      if (!mounted) return;
      setState(() {
        _covers = covers;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingErrorMessage(e, currentAppLocalizations);
        _loading = false;
      });
    }
  }

  void _openOrder(PanelShopCover cover) {
    unawaited(
      showExtend<dynamic>(
        context,
        props: const ExtendProps(forceFull: false),
        builder: (_) => _OrderSheet(cover: cover),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final Widget content;
    if (_loading) {
      content = const SizedBox(
        height: 240,
        child: Center(child: ActivityIndicator()),
      );
    } else if (_error != null) {
      content = SizedBox(
        height: 240,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: AppTextStyle.body
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
                ElasticButton(
                  child: OutlinedButton(
                    onPressed: _load,
                    child: const Text('重试'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (_covers.isEmpty) {
      content = SizedBox(
        height: 240,
        child: Center(
          child: Text(
            '暂无可购套餐',
            style: AppTextStyle.body
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    } else {
      content = LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 680 && _covers.length > 1;
          final width = wide ? (bounds.maxWidth - 16) / 2 : bounds.maxWidth;
          return Wrap(
            spacing: 16,
            children: [
              for (final cover in _covers)
                SizedBox(
                  width: width,
                  child: _StoreCard(
                    cover: cover,
                    onTap: () => _openOrder(cover),
                  ),
                ),
            ],
          );
        },
      );
    }
    final money = ref.watch(
      accountProvider.select((value) => value.userInfo?.money),
    );
    return Scaffold(
      title: '商店',
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          context.sectionsTopPadding + 8,
          16,
          20 + context.bottomInset,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            Text(
                              '选择套餐',
                              style: AppTextStyle.headline.of(context),
                            ),
                            TextButton(
                              onPressed: _loading ? null : _load,
                              child: const Text('刷新'),
                            ),
                          ],
                        ),
                        if (money != null)
                          Text(
                            '钱包余额  ¥ ${money.toStringAsFixed(2)}',
                            style: AppTextStyle.body
                                .of(context)
                                .copyWith(color: colorScheme.primary),
                          ),
                      ],
                    ),
                  ),
                  content,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSheet extends ConsumerStatefulWidget {
  const _OrderSheet({required this.cover});

  final PanelShopCover cover;

  @override
  ConsumerState<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends ConsumerState<_OrderSheet> {
  bool _loading = true;
  String? _error;
  List<PanelShop> _shops = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shops = await ref
          .read(accountProvider.notifier)
          .fetchShops(widget.cover.coverId);
      if (!mounted) return;
      setState(() {
        _shops = shops;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingErrorMessage(e, currentAppLocalizations);
        _loading = false;
      });
    }
  }

  Future<void> _confirm(PanelShop shop) async {
    final wallet = ref.read(accountProvider).userInfo?.money ?? 0;
    final price = shop.price;
    if (wallet < price) {
      final go = await dialogs.showMessage(
        title: '余额不足',
        message: TextSpan(
          text:
              '当前余额 ¥ ${wallet.toStringAsFixed(2)}，'
              '该套餐需 ¥ ${price.toStringAsFixed(2)}。\n'
              '请先在网页端充值后重试。',
        ),
        confirmText: '去充值',
      );
      if (go == true) {
        await globalState.safeRun(() async {
          await dialogs.openUrl('$defaultPanelWebUrl/charge/wallet');
        }, title: '去充值');
      }
      return;
    }
    final ok = await dialogs.showMessage(
      title: '确认下单',
      message: TextSpan(
        text:
            '套餐：${shop.name}\n'
            '周期：${shop.cycleLabel}\n'
            '价格：¥ ${price.toStringAsFixed(2)}\n'
            '钱包余额：¥ ${wallet.toStringAsFixed(2)}（下单后直接抵扣）',
      ),
      confirmText: '下单',
    );
    if (ok != true || !mounted) return;
    final controller = ref.read(accountProvider.notifier);
    Navigator.of(context).pop();
    unawaited(
      globalState.safeRun(() => controller.buyShop(shop.id), title: '下单'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final Widget body;
    if (_loading) {
      body = const SizedBox(
        height: 200,
        child: Center(child: ActivityIndicator()),
      );
    } else if (_error != null) {
      body = SizedBox(
        height: 200,
        child: Center(
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: AppTextStyle.body
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    } else if (_shops.isEmpty) {
      body = SizedBox(
        height: 200,
        child: Center(
          child: Text(
            '该套餐暂无在售周期',
            style: AppTextStyle.body
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    } else {
      body = ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: widget.cover.shopName,
            items: [
              for (final shop in _shops)
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.profiles),
                  title: Text('${shop.name} · ${shop.cycleLabel}'),
                  subtitle: Text(
                    '${shop.bandwidth}GB · '
                    '${shop.speedLimit == 0 ? '不限速' : '${shop.speedLimit}MBps'}',
                  ),
                  trailing: Text(
                    '¥ ${shop.price.toStringAsFixed(2)}',
                    style: AppTextStyle.body
                        .of(context, emphasized: true)
                        .copyWith(color: colorScheme.primary),
                  ),
                  onTap: () => _confirm(shop),
                ),
            ],
          ),
        ],
      );
    }
    return Scaffold(title: '选择周期', body: body);
  }
}

class _StoreCard extends StatelessWidget {
  const _StoreCard({required this.cover, required this.onTap});

  final PanelShopCover cover;
  final VoidCallback onTap;

  String get _price {
    final value = cover.price;
    final text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
    return '¥ $text${cover.category == 'cycle' ? ' / 月' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PressSurface(
        fill: colorScheme.surfaceContainerLow,
        shape: AppShape.lg,
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      cover.shopName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.headline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ),
                  if (cover.hot)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: ShapeDecoration(
                        color: colorScheme.primaryContainer,
                        shape: AppShape.all(AppCorner.sm),
                      ),
                      child: Text(
                        '热门',
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: colorScheme.onPrimaryContainer),
                      ),
                    ),
                  Text(
                    _price,
                    style: AppTextStyle.headline
                        .of(context, emphasized: true)
                        .copyWith(color: colorScheme.primary),
                  ),
                ],
              ),
              if (cover.bandwidth > 0)
                Text(
                  '${cover.bandwidth} GB  ·  ${cover.speedLimit == 0 ? '不限速' : '${cover.speedLimit} MB/s'}',
                  style: AppTextStyle.subheadline
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              for (final feature in cover.features)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: GlyphIcon(
                        feature.support
                            ? AppGlyphs.checkCircle
                            : AppGlyphs.close,
                        size: 14,
                        color: feature.support
                            ? colorScheme.primary
                            : colorScheme.outline,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        feature.name,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              color: feature.support
                                  ? colorScheme.onSurface
                                  : colorScheme.outline,
                            ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
