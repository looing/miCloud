import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/account/account.dart';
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

class _SimplePanelViewState extends ConsumerState<SimplePanelView>
    with SingleTickerProviderStateMixin {
  bool _busy = false;

  /// 当前忙碌是“打开代理”还是“关闭代理”，供提示文案使用。
  bool _starting = false;

  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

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
    _sweep.repeat();
    final startedAt = DateTime.now();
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
      // 保证“正在打开/关闭”动效至少展示一瞬，避免一闪而过。
      const minShow = Duration(milliseconds: 900);
      final elapsed = DateTime.now().difference(startedAt);
      if (elapsed < minShow) {
        await Future.delayed(minShow - elapsed);
      }
      if (mounted) {
        _sweep
          ..stop()
          ..value = 0;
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
    final foreground = running ? colorScheme.onPrimary : colorScheme.primary;
    final currentLabel = (selectedName?.isNotEmpty ?? false)
        ? selectedName!
        : '暂无节点';
    final controls = Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: context.sectionsTopPadding,
      ),
      child: Column(
        children: [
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
                            color: alert.danger ? colorScheme.error : null,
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
          generateSection(
            items: [
              if (group == null || rawGroup == null || options.isEmpty)
                const ListItem(
                  leading: GlyphIcon(AppGlyphs.proxies),
                  title: Text('暂无可选节点，请先登录并同步订阅'),
                )
              else
                ListItem.open(
                  leading: const GlyphIcon(AppGlyphs.proxies),
                  title: Text(currentLabel),
                  widget: _NodePickerSheet(groupName: group.name),
                  forceFull: false,
                  trailing: Text(
                    delayLabel ?? '',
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
                textBuilder: (value) => value.label,
                onChanged: (value) {
                  ref
                      .read(patchClashConfigProvider.notifier)
                      .update((state) => state.copyWith(mode: value));
                },
              ),
            ],
          ),
        ],
      ),
    );
    final toggle = _buildProxyToggle(
      context,
      running: running,
      colorScheme: colorScheme,
      foreground: foreground,
    );
    return Scaffold(
      title: '首页',
      body: LayoutBuilder(
        builder: (context, bounds) {
          final wide = system.isDesktop && bounds.maxWidth >= 720;
          return Stack(
            children: [
              Positioned.fill(
                child: GlobeBackdrop(
                  active: running,
                  zoom: 1.5,
                  alignment: wide ? 0.78 : 0.55,
                ),
              ),
              if (wide)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    16 + context.bottomInset,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Center(
                          child: SingleChildScrollView(child: controls),
                        ),
                      ),
                      Expanded(
                        flex: 6,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: toggle,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Column(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: bounds.maxHeight * 0.65,
                      ),
                      child: SingleChildScrollView(child: controls),
                    ),
                    Expanded(
                      flex: 4,
                      child: Center(
                        child: FittedBox(fit: BoxFit.scaleDown, child: toggle),
                      ),
                    ),
                    SizedBox(height: 16 + context.bottomInset),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  /// 圆形代理开关：光晕 + 投影，切换时颜色、阴影与内容带过渡动效。
  Widget _buildProxyToggle(
    BuildContext context, {
    required bool running,
    required ColorScheme colorScheme,
    required Color foreground,
  }) {
    final primary = colorScheme.primary;
    final label = _busy
        ? (_starting ? '正在打开…' : '正在关闭…')
        : (running ? '关闭代理' : '打开代理');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 固定高度包裹、光晕允许溢出，让按钮与状态行的间距更紧凑。
        SizedBox(
          height: 200,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // 外层光晕：运行中更浓，切换时渐变。
              SizedBox(
                width: 252,
                height: 252,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        primary.withValues(alpha: running ? 0.3 : 0.14),
                        primary.withValues(alpha: 0),
                      ],
                      stops: const [0.38, 1],
                    ),
                  ),
                ),
              ),
              // 主按钮：填充色由 PressSurface 平滑过渡，投影随状态增强。
              AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: running
                          ? primary.withValues(alpha: 0.45)
                          : const Color(0x1F000000),
                      blurRadius: running ? 34 : 16,
                      spreadRadius: running ? 5 : 0,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: PressSurface(
                  fill: running ? primary : colorScheme.primaryContainer,
                  shape: AppShape.circle,
                  onPressed: _busy ? null : _toggleProxy,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(running),
                    tween: Tween(begin: 0.94, end: 1),
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutBack,
                    builder: (context, scale, child) {
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: SizedBox.square(
                      dimension: 150,
                      child: Center(
                        child: TweenAnimationBuilder<Color?>(
                          tween: ColorTween(end: foreground),
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          builder: (context, color, _) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                GlyphIcon(
                                  AppGlyphs.vpn,
                                  size: 40,
                                  color: color,
                                ),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  transitionBuilder: (child, animation) {
                                    return FadeTransition(
                                      opacity: animation,
                                      child: ScaleTransition(
                                        scale: animation,
                                        child: child,
                                      ),
                                    );
                                  },
                                  child: Text(
                                    label,
                                    key: ValueKey(label),
                                    style: AppTextStyle.body
                                        .of(context, emphasized: true)
                                        .copyWith(color: color),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 进行中：外圈扫描（打开顺时针，关闭逆时针）。
              if (_busy)
                AnimatedBuilder(
                  animation: _sweep,
                  builder: (context, _) {
                    return CustomPaint(
                      size: const Size.square(172),
                      painter: _SweepRingPainter(
                        progress: _sweep.value,
                        color: primary,
                        clockwise: _starting,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: running ? primary : colorScheme.outline,
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Text(
                running ? '代理运行中' : '代理未开启',
                key: ValueKey(running),
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 节点选择面板：每项带测速图标，顶部一键测速。
class _NodePickerSheet extends ConsumerWidget {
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
          top: context.sectionsTopPadding,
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

/// 扫描进度环：弧面带拖尾渐变、头部高亮小圆点；打开时顺时针，关闭时逆时针。
class _SweepRingPainter extends CustomPainter {
  const _SweepRingPainter({
    required this.progress,
    required this.color,
    this.clockwise = true,
  });

  final double progress;
  final Color color;
  final bool clockwise;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 3;
    final rect = Rect.fromCircle(center: center, radius: radius);
    // 底环
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = color.withValues(alpha: 0.14),
    );
    // 扫描弧：顺时针时角度递增，逆时针时角度递减。
    const sweep = math.pi * 0.78;
    final direction = clockwise ? 1.0 : -1.0;
    final start = direction * progress * 2 * math.pi - math.pi / 2;
    final headAngle = clockwise ? start + sweep : start;
    final fade = color.withValues(alpha: 0);
    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: start,
          endAngle: start + sweep,
          colors: clockwise ? [fade, color] : [color, fade],
        ).createShader(rect),
    );
    // 弧的头部亮点（始终位于运动方向的前端）
    canvas.drawCircle(
      Offset(
        center.dx + radius * math.cos(headAngle),
        center.dy + radius * math.sin(headAngle),
      ),
      3,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SweepRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.clockwise != clockwise;
  }
}
