import 'package:fl_clash/common/client_version.dart';
import 'dart:async';
import 'dart:io';

import 'package:fl_clash/account/diagnostics.dart';
import 'package:fl_clash/enum/enum.dart';

import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/notice_center.dart';
import 'package:fl_clash/views/account_center.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'theme.dart';

/// 我的：账号（头像/邮箱）、套餐（剩余时间/剩余流量）、钱包余额、
/// 设置（语言/主题/常规/VPN）与退出登录。
class ToolsView extends ConsumerStatefulWidget {
  const ToolsView({super.key});

  @override
  ConsumerState<ToolsView> createState() => _ToolViewState();
}

class _ToolViewState extends ConsumerState<ToolsView> {
  @override
  void initState() {
    super.initState();
    unawaited(
      globalState.safeRun(
        () => ref.read(accountProvider.notifier).refreshUserInfo(),
        title: '获取账号信息',
      ),
    );
  }

  Widget _getSettingList({required bool tunEnabled}) {
    return generateSection(
      title: context.appLocalizations.settings,
      items: [
        const _LocaleItem(),
        const _ThemeItem(),
        const _GeneralItem(),
        ListItem.toggle(
          leading: const GlyphIcon(AppGlyphs.vpn),
          title: const Text('VPN（TUN）'),
          value: tunEnabled,
          onChanged: (value) {
            ref
                .read(patchClashConfigProvider.notifier)
                .update((state) => state.copyWith.tun(enable: value));
          },
        ),
      ],
    );
  }

  Widget _getAccountSection(AccountState account) {
    final info = account.userInfo;
    final displayEmail = (info?.email.isNotEmpty ?? false)
        ? info!.email
        : account.email;
    final avatarLabel = (info?.username.isNotEmpty ?? false)
        ? info!.username
        : displayEmail;
    return generateSection(
      title: '账户',
      items: [
        ListItem(
          leading: _Avatar(
            label: avatarLabel,
            url: _avatarUrl(account.baseUrl, info?.avatar ?? ''),
          ),
          subtitle: Text(displayEmail),
          title: (info?.username.isNotEmpty ?? false)
              ? Text(info!.username)
              : Text(displayEmail),
        ),
      ],
    );
  }

  Widget _getAboutSection() {
    final info = globalState.packageInfo;
    final version = clientVersion(info.version);
    return generateSection(
      title: '关于',
      items: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.info),
          title: const Text('版本'),
          trailing: Text(version),
          onTap: () => copyVersion(version),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.sync),
          title: Text(context.appLocalizations.checkUpdate),
          onTap: () => AboutView.checkUpdate(context, ref),
        ),
      ],
    );
  }

  Widget _getPlanSection(AccountState account, Profile? profile) {
    final info = account.userInfo;
    final unusedPlans = account.unusedPlans;
    final days = account.planLeftDay;
    final remaining = account.trafficLeftGb;
    final expire = info?.gradeExpire;
    final fallback = profile?.subscriptionInfo;
    final leftTime = days != null
        ? (days < 0
              ? '长期有效'
              : days == 0
              ? '今天到期'
              : '$days 天')
        : expire != null
        ? _expireLabel(expire)
        : fallback != null && fallback.expire > 0
        ? _expireLabel(
            DateTime.fromMillisecondsSinceEpoch(fallback.expire * 1000),
          )
        : '--';
    // panel 的 leftTrafficGb 已带单位（如 "198.94 GB"），直接展示。
    final rawTraffic = info?.leftTrafficGb ?? '';
    final leftTraffic = remaining != null
        ? '${remaining.toStringAsFixed(2)} GB'
        : rawTraffic.isNotEmpty
        ? rawTraffic
        : fallback != null && fallback.total > 0
        ? _gbLabel(fallback.total - fallback.upload - fallback.download)
        : '--';
    return generateSection(
      title: '套餐',
      items: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.clock),
          title: const Text('剩余时间'),
          trailing: Text(leftTime),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.dataUsage),
          title: const Text('剩余流量'),
          trailing: Text(leftTraffic),
        ),
        ListItem.open(
          leading: const GlyphIcon(AppGlyphs.profiles),
          title: const Text('未使用套餐'),
          trailing: Text('${unusedPlans.length} 个'),
          widget: _UnusedPlansView(plans: unusedPlans),
        ),
      ],
    );
  }

  Widget _getWalletSection(PanelUserInfo? info) {
    final money = info == null ? '--' : '¥ ${info.money.toStringAsFixed(2)}';
    return generateSection(
      title: '钱包',
      items: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.account),
          title: const Text('余额'),
          trailing: Text(money),
        ),
      ],
    );
  }

  bool _checking = false;

  Future<void> _diagnose() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final account = ref.read(accountProvider);
      final host = Uri.tryParse(account.baseUrl)?.host ?? '';
      final active = ref.read(isStartProvider) && !ref.read(suspendProvider);
      final group = ref
          .read(groupsProvider)
          .where((g) => g.type == GroupType.Selector)
          .firstOrNull;
      final selected =
          group?.getCurrentSelectedName(
            ref.read(selectedMapProvider)[group.name] ?? '',
          ) ??
          '';
      final core = ref.read(coreHandlerProvider);
      final testUrl = ref.read(realTestUrlProvider(group?.testUrl));
      final l = context.appLocalizations;
      final checks = <String, Future<bool> Function()>{
        'DNS': () async =>
            host.isNotEmpty && (await InternetAddress.lookup(host)).isNotEmpty,
        'Panel API': () async {
          if (!mounted || account.status != AccountStatus.loggedIn) {
            return false;
          }
          await ref.read(accountProvider.notifier).refreshUserInfo();
          return mounted && ref.read(accountProvider).userInfo != null;
        },
      };
      final results = await runChecks(checks);
      if (!mounted) return;
      final current = ref.read(accountProvider);
      final managed =
          current.managedProfileId != null &&
          current.managedProfileId == ref.read(currentProfileProvider)?.id;
      final limit = current.planLeftDay;
      results[l.profile] = managed;
      results[l.traffic] = current.trafficLeftGb == null
          ? null
          : current.trafficLeftGb! > 0;
      results[l.core] = active;
      if (!Platform.isAndroid) {
        results['${l.systemProxy} / TUN'] =
            ref.read(networkSettingProvider).systemProxy ||
            ref.read(patchClashConfigProvider).tun.enable;
      }
      int? delay;
      if (active &&
          managed &&
          selected.isNotEmpty &&
          ref.read(isStartProvider)) {
        try {
          final measured = await core
              .testDelay(
                TestDelayParams(
                  proxyName: selected,
                  testUrl: testUrl,
                  timeout: 5000,
                ),
              )
              .timeout(const Duration(seconds: 8));
          delay = measured.value;
        } on Object {
          delay = -1;
        }
      }
      if (!mounted) return;
      final report = [
        'miCloud ${clientVersion(globalState.packageInfo.version)} · ${Platform.operatingSystem}',
        ...diagnosticLines(results),
        if (limit != null && limit >= 0) l.profileDaysLeft(limit),
        '${l.delay}: ${delay == null
            ? '—'
            : delay < 0
            ? '✗'
            : '${delay}ms'}',
        if (!managed) '→ ${l.accountSync}',
      ].join('\n');
      final copy = await dialogs.showMessage(
        title: l.healthCheck,
        message: TextSpan(text: report),
        confirmText: l.copy,
      );
      if (copy == true) await Clipboard.setData(ClipboardData(text: report));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await dialogs.showMessage(
      title: '退出登录',
      message: const TextSpan(text: '退出后网络代理将不可用，确定退出吗？'),
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    await globalState.safeRun(
      ref.read(accountProvider.notifier).logout,
      title: '退出登录',
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    final profile = ref.watch(currentProfileProvider);
    final tunEnabled = ref.watch(
      patchClashConfigProvider.select((state) => state.tun.enable),
    );
    final overview = [
      _getAccountSection(account),
      _getPlanSection(account, profile),
      _getWalletSection(account.userInfo),
      generateSection(
        items: [
          ListItem.open(
            leading: const GlyphIcon(AppGlyphs.info),
            title: Text(context.appLocalizations.noticeCenter),
            widget: const NoticeCenterView(),
          ),
          ListItem.open(
            leading: const GlyphIcon(AppGlyphs.profiles),
            title: Text(context.appLocalizations.accountOrders),
            widget: const OrdersView(),
          ),
          ListItem.open(
            leading: const GlyphIcon(AppGlyphs.account),
            title: Text(context.appLocalizations.accountChange),
            widget: const PasswordView(),
          ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.info),
            title: Text(context.appLocalizations.healthCheck),
            trailing: _checking ? const Text('…') : null,
            onTap: _diagnose,
          ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.refresh),
            title: Text(context.appLocalizations.accountSync),
            onTap: () => globalState.safeRun(
              ref.read(accountProvider.notifier).syncSubscription,
              title: context.appLocalizations.accountSync,
            ),
          ),
        ],
      ),
    ];
    final settings = [
      _getSettingList(tunEnabled: tunEnabled),
      _getAboutSection(),
      generateSection(
        items: [
          ListItem(
            leading: const GlyphIcon(AppGlyphs.close),
            title: const Text('退出登录'),
            onTap: _logout,
          ),
        ],
      ),
    ];
    return Scaffold(
      title: '我的',
      body: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 760;
          final items = wide
              ? <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 20,
                    children: [
                      Expanded(child: Column(children: overview)),
                      Expanded(child: Column(children: settings)),
                    ],
                  ),
                ]
              : [...overview, ...settings];
          final inset = ((bounds.maxWidth - 1000) / 2).clamp(
            16.0,
            double.infinity,
          );
          return PrismListView(
            key: toolsStoreKey,
            itemCount: items.length,
            itemBuilder: (_, i) => items[i],
            padding: EdgeInsets.fromLTRB(
              inset,
              context.sectionsTopPadding,
              inset,
              20 + context.bottomInset,
            ),
          );
        },
      ),
    );
  }

  Future<void> copyVersion(String version) async {
    await Clipboard.setData(ClipboardData(text: version));
    dialogs.showBanner('复制成功', level: BannerLevel.success);
  }
}

/// 未使用套餐：从「我的」进入后再展示具体列表。
class _UnusedPlansView extends StatelessWidget {
  const _UnusedPlansView({required this.plans});

  final List<PanelBought> plans;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      title: '未使用套餐',
      body: Stack(
        children: [
          if (plans.isEmpty)
            Center(
              child: Text(
                '暂无未使用套餐',
                style: AppTextStyle.body
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            )
          else
            ListView(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: context.sectionsTopPadding,
                bottom: 20 + context.bottomInset,
              ),
              children: [
                generateSection(
                  items: [
                    for (final plan in plans)
                      ListItem(
                        leading: const GlyphIcon(AppGlyphs.profiles),
                        title: Text(plan.shopName),
                        subtitle: Text(
                          plan.datetime == null
                              ? '待使用'
                              : '购买于 ${plan.datetime!.year}-${_two(plan.datetime!.month)}-${_two(plan.datetime!.day)}',
                        ),
                        trailing: Text('¥ ${plan.price.toStringAsFixed(2)}'),
                      ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}

String _avatarUrl(String baseUrl, String avatar) {
  if (avatar.isEmpty) return '';
  if (avatar.startsWith('http://') || avatar.startsWith('https://')) {
    return avatar;
  }
  return '$baseUrl$avatar';
}

String _two(int value) => value.toString().padLeft(2, '0');

String _expireLabel(DateTime expire) {
  final date = '${expire.year}-${_two(expire.month)}-${_two(expire.day)}';
  final days = expire.difference(DateTime.now()).inDays;
  return days > 0 ? '$date（剩 $days 天）' : '$date（已到期）';
}

String _gbLabel(int bytes) {
  final gb = bytes / (1024 * 1024 * 1024);
  return '${gb.toStringAsFixed(2)} GB';
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.label, required this.url});

  final String label;
  final String url;

  static const _size = 44.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final initial = label.isEmpty ? '?' : label.substring(0, 1).toUpperCase();
    final fallback = Container(
      width: _size,
      height: _size,
      decoration: ShapeDecoration(
        color: colorScheme.primaryContainer,
        shape: AppShape.circle,
      ),
      child: Center(
        child: Text(
          initial,
          style: AppTextStyle.headline
              .of(context, emphasized: true)
              .copyWith(color: colorScheme.onPrimaryContainer),
        ),
      ),
    );
    if (url.isEmpty) return fallback;
    return ClipOval(
      child: SizedBox.square(
        dimension: _size,
        child: Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

class _LocaleItem extends ConsumerWidget {
  const _LocaleItem();

  String _getLocaleString(BuildContext context, Locale? locale) {
    if (locale == null) return context.appLocalizations.defaultText;
    return locale.label;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(
      appSettingProvider.select((state) => state.locale),
    );
    final currentLocale = getLocaleForString(locale);
    return ListItem<Locale?>.options(
      leading: const GlyphIcon(AppGlyphs.language),
      title: Text(context.appLocalizations.language),
      options: [null, ...AppLocalizations.delegate.supportedLocales],
      onChanged: (Locale? locale) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(locale: locale?.toString()));
      },
      textBuilder: (locale) => _getLocaleString(context, locale),
      value: currentLocale,
    );
  }
}

class _ThemeItem extends StatelessWidget {
  const _ThemeItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.paintbrush),
      title: Text(context.appLocalizations.theme),
      widget: const ThemeView(),
    );
  }
}

class _GeneralItem extends StatelessWidget {
  const _GeneralItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.settings),
      title: Text(context.appLocalizations.general),
      widget: const GeneralView(),
    );
  }
}
