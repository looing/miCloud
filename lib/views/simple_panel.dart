import 'dart:async';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/widgets/update_status.dart';

import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/account/quality.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 节点列表里不展示的条目：组内转发组与直连。
const _hiddenNodeNames = {'故障转移', 'DIRECT'};

bool _isHiddenNode(String name) =>
    _hiddenNodeNames.contains(name) || name.toUpperCase() == 'DIRECT';

String? _delayLabel(int? value) {
  if (value == null) return null;
  if (value < 0) return '超时';
  return '${value}ms';
}

/// 首页：余量预警 + 当前节点 + 代理模式 + 圆形代理开关。
class SimplePanelView extends ConsumerStatefulWidget {
  const SimplePanelView({super.key});

  @override
  ConsumerState<SimplePanelView> createState() => _SimplePanelViewState();
}

class _SimplePanelViewState extends ConsumerState<SimplePanelView> {
  bool _busy = false;

  /// 当前忙碌是“打开代理”还是“关闭代理”，供提示文案使用。
  bool _starting = false;

  Group? _primaryGroup(List<Group> groups) {
    return groups
        .where((group) => group.type == GroupType.Selector)
        .firstOrNull;
  }

  Future<void> _toggleProxy() async {
    if (_busy) return;
    final running = ref.read(isStartProvider);
    setState(() {
      _busy = true;
      _starting = !running;
    });
    try {
      final setupAction = ref.read(setupActionProvider.notifier);
      if (running) {
        await setupAction.setRunning(false);
      } else {
        final account = ref.read(accountProvider);
        if (account.status != AccountStatus.loggedIn) return;
        if (account.managedProfileId == null ||
            ref.read(currentProfileProvider)?.id != account.managedProfileId) {
          if (!await ref.read(accountProvider.notifier).syncSubscription() ||
              !mounted) {
            return;
          }
        }
        if (ref.read(accountProvider).managedProfileId == null ||
            ref.read(accountProvider).status != AccountStatus.loggedIn ||
            ref.read(currentProfileProvider)?.id !=
                ref.read(accountProvider).managedProfileId) {
          return;
        }
        ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(systemProxy: true));
        await setupAction.setRunning(true);
      }
    } catch (e) {
      dialogs.showBanner(
        userFacingErrorMessage(e, currentAppLocalizations),
        level: BannerLevel.error,
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  /// 余量预警：流量剩余 ≤20% 提醒、≤10% 加急；套餐 7 天内到期提醒。
  List<({String text, bool danger})> _accountAlerts(AccountState account) {
    final alerts = <({String text, bool danger})>[];
    final left = account.trafficLeftGb;
    final total = account.trafficTotalGb;
    if (left != null && total != null && total > 0) {
      final percent = (left / total * 100).clamp(0.0, 100.0);
      if (percent <= 10) {
        alerts.add((
          text: '剩余流量仅 ${percent.toStringAsFixed(0)}%，点击购买流量包',
          danger: true,
        ));
      } else if (percent <= 20) {
        alerts.add((text: '剩余流量不足 20%，点击购买流量包', danger: false));
      }
    }
    final days = account.planLeftDay;
    if (days != null && days >= 0 && days <= 7) {
      alerts.add((
        text: days == 0 ? '套餐今天到期，点击续费' : '套餐将在 $days 天后到期，点击续费',
        danger: days <= 3,
      ));
    }
    return alerts;
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(currentGroupsStateProvider).value;
    final group = _primaryGroup(groups);
    final rawGroup = group == null
        ? null
        : ref.watch(
            groupsProvider.select((state) => state.getGroup(group.name)),
          );
    final selectedMap = ref.watch(selectedMapProvider);
    final selectedName = group == null
        ? null
        : rawGroup?.getCurrentSelectedName(selectedMap[group.name] ?? '');
    final delay = selectedName == null || selectedName.isEmpty
        ? null
        : ref.watch(
            delayProvider(proxyName: selectedName, testUrl: rawGroup?.testUrl),
          );
    final delayLabel = _delayLabel(delay);
    final options = [
      if (rawGroup != null)
        for (final proxy in rawGroup.all)
          if (!_isHiddenNode(proxy.name)) proxy.name,
    ];
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final running = ref.watch(isStartProvider);
    final alerts = _accountAlerts(ref.watch(accountProvider));
    final colorScheme = context.colorScheme;
    final account = ref.watch(accountProvider);
    final currentLabel = (selectedName?.isNotEmpty ?? false)
        ? selectedName!
        : '暂无节点';

    final days = account.planLeftDay;
    final left = account.trafficLeftGb;
    final total = account.trafficTotalGb;
    final ratio = left != null && total != null && total > 0
        ? (left / total).clamp(0.0, 1.0)
        : null;
    final muted = AppTextStyle.subheadline
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);
    final controls = _card(
      context,
      '连接设置',
      '同步订阅',
      _syncing ? '同步中…' : null,
      _syncing ? null : _sync,
      Column(
        children: [
          if (group == null || rawGroup == null || options.isEmpty)
            const ListItem(
              leading: GlyphIcon(AppGlyphs.proxies),
              title: Text('暂无节点，请同步订阅'),
            )
          else
            ListItem.open(
              leading: const GlyphIcon(AppGlyphs.proxies),
              title: Text(
                currentLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              widget: _NodePickerSheet(groupName: group.name),
              forceFull: false,
              trailing: Text(
                delayLabel ?? '切换',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ListItem<Mode>.options(
            leading: const GlyphIcon(AppGlyphs.rules),
            title: const Text('代理模式'),
            options: const [Mode.rule, Mode.global],
            value: mode == Mode.global ? Mode.global : Mode.rule,
            textBuilder: (value) => value == Mode.global ? '全局' : '规则',
            onChanged: (value) {
              ref
                  .read(patchClashConfigProvider.notifier)
                  .update((state) => state.copyWith(mode: value));
            },
          ),
        ],
      ),
    );
    final plan = _card(
      context,
      '我的套餐',
      '购买套餐',
      null,
      () {
        ref.read(currentPageLabelProvider.notifier).toPage(PageLabel.store);
      },
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: left == null ? '—' : '${left.toStringAsFixed(2)} GB',
                    style: AppTextStyle.headline
                        .of(context)
                        .copyWith(fontSize: 21),
                  ),
                  TextSpan(
                    text: total == null
                        ? ' 剩余'
                        : ' 剩余 / ${total.toStringAsFixed(1)} GB',
                    style: muted,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ClipPath(
              clipper: const ShapeBorderClipper(shape: AppShape.sm),
              child: ColoredBox(
                color: colorScheme.surfaceContainerHighest,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: ratio ?? 0,
                    child: Container(
                      height: 6,
                      color: ratio != null && ratio <= 0.1
                          ? colorScheme.error
                          : colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              days == null
                  ? '有效期待同步'
                  : days < 0
                  ? '长期有效'
                  : days == 0
                  ? '今天到期'
                  : '还有 $days 天到期',
              style: muted,
            ),
          ],
        ),
      ),
    );
    return Scaffold(
      title: '首页',
      body: LayoutBuilder(
        builder: (context, bounds) {
          // During a window resize the outgoing sidebar can still occupy
          // most of the width for one frame.
          final wide = bounds.maxWidth >= 720;
          final gap = wide ? 20.0 : 14.0;
          final content = SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              wide ? 20 : 16,
              context.sectionsTopPadding + 8,
              wide ? 20 : 16,
              context.bottomInset + 20,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UpdateStatusSlot(gap: gap),
                    _hero(context, running, wide, currentLabel),
                    SizedBox(height: gap),
                    if (alerts.isNotEmpty)
                      generateSection(
                        items: [
                          for (final alert in alerts)
                            ListItem(
                              leading: GlyphIcon(
                                AppGlyphs.warning,
                                color: alert.danger
                                    ? colorScheme.error
                                    : colorScheme.onSurfaceVariant,
                              ),
                              title: Text(
                                alert.text,
                                style: AppTextStyle.body
                                    .of(context)
                                    .copyWith(
                                      color: alert.danger
                                          ? colorScheme.error
                                          : null,
                                    ),
                              ),
                              onTap: () {
                                ref
                                    .read(currentPageLabelProvider.notifier)
                                    .toPage(PageLabel.store);
                              },
                            ),
                        ],
                      ),

                    if (wide)
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: gap,
                          children: [
                            Expanded(child: controls),
                            Expanded(child: plan),
                          ],
                        ),
                      )
                    else ...[
                      controls,
                      SizedBox(height: gap),
                      plan,
                    ],
                  ],
                ),
              ),
            ),
          );
          if (bounds.maxWidth >= 300) return content;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: 300, child: content),
          );
        },
      ),
    );
  }

  bool _syncing = false;
  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final account = ref.read(accountProvider.notifier);
      await globalState.safeRun(() async {
        final ok = await account.syncSubscription();
        if (mounted && ok) {
          await account.refreshUserInfo();
          if (mounted) dialogs.showBanner('订阅已同步');
        }
      }, title: '同步订阅');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Widget _card(
    BuildContext context,
    String title,
    String action,
    String? pending,
    VoidCallback? onTap,
    Widget child,
  ) {
    final colors = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShape.lg.copyWith(
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.46),
          ),
        ),
        color: colors.surfaceContainerLow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 18, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: AppTextStyle.headline.of(context),
                    ),
                  ),
                  TextButton(onPressed: onTap, child: Text(pending ?? action)),
                ],
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }

  Widget _hero(BuildContext context, bool running, bool wide, String node) {
    const white = Color(0xFFFFFFFF);
    final accent = running ? const Color(0xFF007467) : const Color(0xFF405578);
    final size = wide ? 112.0 : 86.0;
    return ClipPath(
      clipper: const ShapeBorderClipper(shape: AppShape.lg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: running
                ? const [
                    Color(0xFF115BC5),
                    Color(0xFF007B9B),
                    Color(0xFF009989),
                  ]
                : const [Color(0xFF324363), Color(0xFF263657)],
          ),
        ),
        child: CustomPaint(
          painter: const _FlowPainter(),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 40 : 22,
              vertical: wide ? 54 : 34,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: running
                                  ? const Color(0xFF6DF3BF)
                                  : const Color(0xFFB0CBFF),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              'miCloud',
                              style: AppTextStyle.body
                                  .of(context, emphasized: true)
                                  .copyWith(color: white, letterSpacing: 0.6),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _busy
                            ? (_starting ? '连接中…' : '断开中…')
                            : running
                            ? '已连接'
                            : '未连接',
                        style: AppTextStyle.headline
                            .of(context)
                            .copyWith(
                              color: white,
                              fontSize: wide ? 36 : 28,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        node,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.body
                            .of(context)
                            .copyWith(color: const Color(0xFFDDEAFF)),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: wide ? 40 : 16),
                Container(
                  margin: EdgeInsets.symmetric(horizontal: wide ? 30 : 0),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: white.withValues(alpha: 0.16),
                    border: Border.all(color: white.withValues(alpha: 0.28)),
                  ),
                  child: PressSurface(
                    shape: AppShape.circle,
                    fill: white,
                    onPressed: _busy ? null : _toggleProxy,
                    child: SizedBox.square(
                      dimension: size,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 5,
                          children: [
                            GlyphIcon(
                              AppGlyphs.vpn,
                              size: wide ? 36 : 28,
                              color: accent,
                            ),
                            Text(
                              _busy
                                  ? '请稍候'
                                  : running
                                  ? '断开'
                                  : '连接',
                              style: AppTextStyle.body
                                  .of(context, emphasized: true)
                                  .copyWith(color: accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  const _FlowPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final center = Offset(w * 0.83, h * 0.5);
    for (var i = 1; i <= 7; i++) {
      canvas.drawCircle(
        center,
        h * (0.28 + i * 0.14),
        Paint()..color = const Color(0x08FFFFFF),
      );
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < 23; i++) {
      final t = i / 22;
      pen.color = const Color(0xFFFFFFFF).withValues(alpha: 0.07 + t * 0.12);
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.12, h * (1.1 + t * 0.36))
          ..cubicTo(
            w * 0.53,
            h * (1.1 - t * 1.55),
            w * 0.66,
            h * (0.25 + t * 1.36),
            w * 1.08,
            h * (t - 0.43),
          ),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowPainter oldDelegate) => false;
}

/// 节点选择面板：每项带测速图标，顶部一键测速。
class _NodePickerSheet extends ConsumerWidget {
  Future<void> _recommend(BuildContext context, WidgetRef ref) async {
    final l = context.appLocalizations;
    final profile = ref.read(currentProfileProvider)?.id;
    final account = ref.read(accountProvider);
    bool current() =>
        context.mounted &&
        ModalRoute.of(context)?.isCurrent != false &&
        ref.read(currentProfileProvider)?.id == profile &&
        ref.read(accountProvider).accessToken == account.accessToken &&
        ref.read(accountProvider).baseUrl == account.baseUrl;
    Set<String> eligibleNames() {
      const excluded = {
        'direct',
        'reject',
        'rejectdrop',
        'selector',
        'urltest',
        'fallback',
        'loadbalance',
        'relay',
      };
      final group = ref.read(groupsProvider).getGroup(groupName);
      return {
        if (group != null)
          for (final proxy in group.all)
            if (!_isHiddenNode(proxy.name) &&
                !excluded.contains(proxy.type.toLowerCase()))
              proxy.name,
      };
    }

    final samples = <String, int>{};
    final managed =
        profile != null &&
        account.status == AccountStatus.loggedIn &&
        account.managedProfileId == profile;
    final hints = managed
        ? PanelApi.qualitySummary(account.baseUrl, account.accessToken)
        : null;
    await ref
        .read(proxiesActionProvider.notifier)
        .delayTestPageGroup(groupName, matchSearch: false, samples: samples);
    final summary = await hints;
    if (!current()) {
      return;
    }
    final names = eligibleNames();
    samples.removeWhere((name, _) => !names.contains(name));
    final best = recommendNode(samples, summary);
    if (best == null) {
      dialogs.showBanner(l.qualityNone);
      return;
    }
    final ok = await dialogs.showMessage(
      title: best.mixed ? l.qualityMixed : l.qualityLocal,
      message: TextSpan(text: '${best.name} · ${best.ms} ms'),
      confirmText: l.qualitySwitch,
    );
    if (ok != true || !current() || !eligibleNames().contains(best.name)) {
      return;
    }
    ref
        .read(proxiesActionProvider.notifier)
        .changeProxyDebounce(groupName, best.name);
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final l = context.appLocalizations;
    final account = ref.read(accountProvider);
    bool valid() =>
        account.status == AccountStatus.loggedIn &&
        account.managedProfileId != null &&
        ref.read(currentProfileProvider)?.id == account.managedProfileId &&
        ref.read(accountProvider).accessToken == account.accessToken &&
        ref.read(accountProvider).baseUrl == account.baseUrl;
    if (!valid()) {
      dialogs.showBanner(l.qualityUnavailable);
      return;
    }
    if (await dialogs.showMessage(
              title: l.qualityShare,
              message: TextSpan(text: l.qualityConsent),
            ) !=
            true ||
        !context.mounted ||
        !valid()) {
      return;
    }
    var sent = false;
    try {
      final results = <String, int>{};
      await ref
          .read(proxiesActionProvider.notifier)
          .delayTestPageGroup(groupName, matchSearch: false, samples: results);
      if (!context.mounted || !valid()) return;
      if (results.isNotEmpty) {
        sent = await PanelApi.shareQuality(
          account.baseUrl,
          account.accessToken,
          results,
        );
      }
    } on Object {
      sent = false;
    }
    if (context.mounted) {
      dialogs.showBanner(sent ? l.qualitySent : l.qualityUnavailable);
    }
  }

  const _NodePickerSheet({required this.groupName});

  final String groupName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(
      groupsProvider.select((state) => state.getGroup(groupName)),
    );
    final selectedMap = ref.watch(selectedMapProvider);
    final currentName = group?.getCurrentSelectedName(
      selectedMap[groupName] ?? '',
    );
    final testing = ref.watch(
      delayTestingGroupsProvider.select((state) => state.contains(groupName)),
    );
    final proxies = [
      if (group != null)
        for (final proxy in group.all)
          if (!_isHiddenNode(proxy.name)) proxy,
    ];
    return Scaffold(
      title: '选择节点',
      body: ListView(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: context.sectionsTopPadding + 8,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          generateSection(
            items: [
              ListItem(
                leading: const GlyphIcon(AppGlyphs.speed),
                title: const Text('一键测速'),
                trailing: testing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: ActivityIndicator(),
                      )
                    : null,
                onTap: testing || group == null
                    ? null
                    : () {
                        unawaited(
                          ref
                              .read(proxiesActionProvider.notifier)
                              .delayTestPageGroup(
                                groupName,
                                matchSearch: false,
                              ),
                        );
                      },
              ),
              ListItem(
                leading: const GlyphIcon(AppGlyphs.proxies),
                title: Text(context.appLocalizations.qualityRecommend),
                onTap: testing || group == null
                    ? null
                    : () => _recommend(context, ref),
              ),
              ListItem(
                leading: const GlyphIcon(AppGlyphs.speed),
                title: Text(context.appLocalizations.qualityShare),
                onTap: testing || group == null
                    ? null
                    : () => _share(context, ref),
              ),
            ],
          ),
          generateSection(
            items: [
              for (final proxy in proxies)
                _NodeRow(
                  groupName: groupName,
                  proxy: proxy,
                  testUrl: group?.testUrl,
                  selected: proxy.name == currentName,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NodeRow extends ConsumerWidget {
  const _NodeRow({
    required this.groupName,
    required this.proxy,
    required this.testUrl,
    required this.selected,
  });

  final String groupName;
  final Proxy proxy;
  final String? testUrl;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final delay = ref.watch(
      delayProvider(proxyName: proxy.name, testUrl: testUrl),
    );
    final phase = ref.watch(
      delayTestPhaseProvider(proxyName: proxy.name, testUrl: testUrl),
    );
    final testing = phase != null;
    final delayLabel = _delayLabel(delay);
    final colorScheme = context.colorScheme;
    return ListItem(
      leading: selected
          ? GlyphIcon(AppGlyphs.check, color: colorScheme.primary)
          : const SizedBox.square(dimension: 18),
      title: Text(
        proxy.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: selected
            ? AppTextStyle.body
                  .of(context, emphasized: true)
                  .copyWith(color: colorScheme.primary)
            : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (delayLabel != null && !testing)
            Text(
              delayLabel,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    color: delay! < 0 ? colorScheme.error : colorScheme.outline,
                  ),
            ),
          if (testing)
            const SizedBox.square(dimension: 18, child: ActivityIndicator())
          else
            IconButton(
              tooltip: '测速',
              onPressed: () {
                unawaited(
                  ref
                      .read(proxiesActionProvider.notifier)
                      .proxyDelayTest(proxy, testUrl),
                );
              },
              icon: const GlyphIcon(AppGlyphs.speed, size: 18),
            ),
        ],
      ),
      onTap: () {
        // 切换内核实际使用的节点（本地选中态 + 内核 PUT /proxies + 刷新组）。
        ref
            .read(proxiesActionProvider.notifier)
            .changeProxyDebounce(groupName, proxy.name);
        Navigator.of(context).pop();
      },
    );
  }
}
