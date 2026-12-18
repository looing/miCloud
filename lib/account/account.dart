import 'dart:async';

import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/account/token_store.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart' show BannerLevel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AccountStatus { loading, loggedOut, loggedIn }

const _unset = Object();

class AccountState {
  final AccountStatus status;
  final String baseUrl;
  final String email;
  final String accessToken;
  final String refreshToken;
  final int? managedProfileId;
  final PanelUserInfo? userInfo;
  final double? trafficLeftGb;
  final double? trafficTotalGb;
  final int? planLeftDay;
  final List<PanelBought> unusedPlans;

  const AccountState({
    this.status = AccountStatus.loading,
    this.baseUrl = '',
    this.email = '',
    this.accessToken = '',
    this.refreshToken = '',
    this.managedProfileId,
    this.userInfo,
    this.trafficLeftGb,
    this.trafficTotalGb,
    this.planLeftDay,
    this.unusedPlans = const [],
  });

  AccountState copyWith({
    AccountStatus? status,
    String? baseUrl,
    String? email,
    String? accessToken,
    String? refreshToken,
    // 哨兵默认值，使 copyWith(managedProfileId: null) 能真正置空。
    Object? managedProfileId = _unset,
    PanelUserInfo? userInfo,
    Object? trafficLeftGb = _unset,
    Object? trafficTotalGb = _unset,
    Object? planLeftDay = _unset,
    List<PanelBought>? unusedPlans,
  }) {
    return AccountState(
      status: status ?? this.status,
      baseUrl: baseUrl ?? this.baseUrl,
      email: email ?? this.email,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      managedProfileId: identical(managedProfileId, _unset)
          ? this.managedProfileId
          : managedProfileId as int?,
      userInfo: userInfo ?? this.userInfo,
      trafficLeftGb: identical(trafficLeftGb, _unset)
          ? this.trafficLeftGb
          : trafficLeftGb as double?,
      trafficTotalGb: identical(trafficTotalGb, _unset)
          ? this.trafficTotalGb
          : trafficTotalGb as double?,
      planLeftDay: identical(planLeftDay, _unset)
          ? this.planLeftDay
          : planLeftDay as int?,
      unusedPlans: unusedPlans ?? this.unusedPlans,
    );
  }
}

/// 登录 panel 账号并托管其订阅：登录即导入，定时任务负责更新，
/// 退出时删除托管的 profile 并停核。手写 provider，不走代码生成。
class AccountController extends Notifier<AccountState> {
  static const _kBaseUrl = 'panel.baseUrl';
  static const _kEmail = 'panel.email';
  final _tokens = TokenStore();
  static const _kProfileId = 'panel.profileId';

  /// 会话代号：登录、登出时递增。在途请求回来后代号不符即丢弃结果，
  /// 保证退出登录后不会被迟到的同步重新拉起订阅与代理。
  int _session = 0;

  /// 单飞：同一会话内并发调用复用同一次在途同步，避免重复建 profile。
  Future<bool>? _syncing;
  int _syncingSession = -1;
  bool _purchasing = false;

  @override
  AccountState build() {
    final timer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (state.status == AccountStatus.loggedIn) {
        unawaited(
          globalState.safeRun(
            syncSubscription,
            title: currentAppLocalizations.accountSync,
          ),
        );
      }
    });
    ref.onDispose(timer.cancel);
    unawaited(_restore());
    return const AccountState();
  }

  bool _isCurrent(int session) {
    return ref.mounted &&
        session == _session &&
        state.status == AccountStatus.loggedIn;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final base = prefs.getString(_kBaseUrl) ?? '';
      final email = prefs.getString(_kEmail) ?? '';
      final pair = await _tokens.restore(prefs, base, email);
      if (!ref.mounted) return;
      if (pair == null || pair.refresh.isEmpty || base != defaultPanelBaseUrl) {
        state = const AccountState(status: AccountStatus.loggedOut);
        return;
      }
      state = AccountState(
        status: AccountStatus.loggedIn,
        baseUrl: base,
        email: email,
        accessToken: pair.access,
        refreshToken: pair.refresh,
        managedProfileId: prefs.getInt(_kProfileId),
      );
      // 等订阅列表从数据库读出后再认领，避免启动竞态下重复建 profile。
      await ref.read(profilesStreamProvider.future);
      if (!ref.mounted || state.status != AccountStatus.loggedIn) return;
      unawaited(globalState.safeRun(refreshUserInfo, title: '获取账号信息'));
      final id = state.managedProfileId;
      if (id == null || ref.read(profilesProvider).getProfile(id) == null) {
        unawaited(globalState.safeRun(syncSubscription, title: '同步订阅'));
      }
    } catch (e, s) {
      // 恢复失败不能把界面永远卡在 loading，降级到登录页。
      commonPrint.log(
        'restore account failed: ${e.runtimeType}, $s',
        logLevel: LogLevel.warning,
      );
      if (ref.mounted && state.status == AccountStatus.loading) {
        state = const AccountState(status: AccountStatus.loggedOut);
      }
    }
  }

  Future<void> login(String baseUrl, String email, String password) =>
      _signIn(baseUrl, email, (url) => PanelApi.login(url, email, password));

  Future<void> loginWithCode(String baseUrl, String email, String code) =>
      _signIn(baseUrl, email, (url) => PanelApi.codeLogin(url, email, code));

  Future<void> loginWithPasskey(
    String baseUrl,
    String assertionId,
    String domain,
    String credential,
  ) => _signIn(
    baseUrl,
    null,
    (url) => PanelApi.passkeyLogin(url, assertionId, domain, credential),
  );

  Future<void> _signIn(
    String baseUrl,
    String? identity,
    Future<LoginTokens> Function(String) authenticate,
  ) async {
    final session = ++_session;
    final normalized = PanelApi.normalizeBaseUrl(baseUrl);
    if (defaultMicloudBaseUrl.isEmpty) {
      throw MessageException(currentAppLocalizations.accountEndpoint);
    }
    final tokens = await authenticate(normalized);
    final email =
        identity ??
        (await PanelApi.userInfo(
          normalized,
          tokens.accessToken,
          tokens.refreshToken,
        )).info.email.trim();
    if (email.isEmpty) throw const MessageException('未能读取登录账号');
    if (!ref.mounted || session != _session) return;
    final prefs = await SharedPreferences.getInstance();
    await _tokens.save(prefs, normalized, email, (
      access: tokens.accessToken,
      refresh: tokens.refreshToken,
    ));
    await prefs.remove(_kProfileId);
    await prefs.setString(_kBaseUrl, normalized);
    await prefs.setString(_kEmail, email);
    if (!ref.mounted) return;
    state = AccountState(
      status: AccountStatus.loggedIn,
      baseUrl: normalized,
      email: email,
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken,
    );
    unawaited(globalState.safeRun(refreshUserInfo, title: '获取账号信息'));
    unawaited(globalState.safeRun(syncSubscription, title: '同步订阅'));
  }

  /// 拉取账号信息（头像/套餐/钱包），登录后与启动恢复时自动刷新。
  Future<void> refreshUserInfo() async {
    if (state.status != AccountStatus.loggedIn) return;
    final session = _session;
    final current = state;
    try {
      final result = await PanelApi.userInfo(
        current.baseUrl,
        current.accessToken,
        current.refreshToken,
      );
      if (!_isCurrent(session)) return;
      await _persistToken(session, result.accessToken);
      if (!_isCurrent(session)) return;
      state = state.copyWith(userInfo: result.info);
      await _refreshUsage(session);
    } on PanelAuthExpiredException {
      if (session != _session) return;
      await logout();
    }
  }

  /// 用量/剩余天数/未使用套餐：单项失败不影响其他项与主信息。
  Future<void> _refreshUsage(int session) async {
    final current = state;
    try {
      final traffic = await PanelApi.trafficInfo(
        current.baseUrl,
        current.accessToken,
        current.refreshToken,
      );
      if (!_isCurrent(session)) return;
      await _persistToken(session, traffic.accessToken);
      if (!_isCurrent(session)) return;
      state = state.copyWith(
        trafficLeftGb: traffic.left,
        trafficTotalGb: traffic.total,
      );
    } catch (e) {
      commonPrint.log('traffic info ===> $e', logLevel: LogLevel.warning);
    }
    if (!_isCurrent(session)) return;
    try {
      final plan = await PanelApi.planLeftDay(
        state.baseUrl,
        state.accessToken,
        state.refreshToken,
      );
      if (!_isCurrent(session)) return;
      await _persistToken(session, plan.accessToken);
      state = state.copyWith(planLeftDay: plan.leftDay);
    } catch (e) {
      commonPrint.log('plan info ===> $e', logLevel: LogLevel.warning);
    }
    if (!_isCurrent(session)) return;
    try {
      final plans = await PanelApi.unusedPlans(
        state.baseUrl,
        state.accessToken,
        state.refreshToken,
      );
      if (!_isCurrent(session)) return;
      await _persistToken(session, plans.accessToken);
      if (!_isCurrent(session)) return;
      state = state.copyWith(unusedPlans: plans.plans);
    } catch (e) {
      commonPrint.log('unused plans ===> $e', logLevel: LogLevel.warning);
    }
  }

  Future<void> _persistToken(int session, String? accessToken) async {
    if (accessToken == null || !_isCurrent(session)) return;
    final prefs = await SharedPreferences.getInstance();
    if (!_isCurrent(session)) return;
    await _tokens.save(prefs, state.baseUrl, state.email, (
      access: accessToken,
      refresh: state.refreshToken,
    ));
    if (_isCurrent(session)) state = state.copyWith(accessToken: accessToken);
  }

  Future<T> _authorized<T>(
    Future<T> Function(String base, String token) call,
  ) async {
    final session = _session;
    final current = state;
    if (!_isCurrent(session)) throw const PanelAuthExpiredException();
    try {
      try {
        return await call(current.baseUrl, current.accessToken);
      } on PanelAuthExpiredException {
        final fresh = await PanelApi.refresh(
          current.baseUrl,
          current.refreshToken,
        );
        await _persistToken(session, fresh);
        if (!_isCurrent(session)) rethrow;
        return await call(current.baseUrl, fresh);
      }
    } on PanelAuthExpiredException {
      if (_isCurrent(session)) await logout();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> notices({
    Map<String, int>? options,
    int? readId,
  }) async {
    final session = _session;
    final result = await _authorized(
      (base, token) =>
          PanelApi.notices(base, token, options: options, readId: readId),
    );
    if (!_isCurrent(session)) throw const PanelAuthExpiredException();
    return result;
  }

  Future<List<PanelBought>> orders(int page) =>
      _authorized((base, token) => PanelApi.orders(base, token, page));

  Future<void> changePassword(String old, String password) async {
    final session = _session;
    await _authorized(
      (base, token) => PanelApi.changePassword(base, token, old, password),
    );
    if (_isCurrent(session)) await logout();
  }

  Future<void> buyShop(int shopId) async {
    if (_purchasing || state.status != AccountStatus.loggedIn) return;
    _purchasing = true;
    final session = _session;
    final current = state;
    try {
      final fresh = await PanelApi.buy(
        current.baseUrl,
        current.accessToken,
        current.refreshToken,
        shopId,
      );
      await _persistToken(session, fresh);
      if (!_isCurrent(session)) return;
      dialogs.showBanner(
        currentAppLocalizations.accountPaid,
        level: BannerLevel.success,
      );
      unawaited(
        globalState.safeRun(
          refreshUserInfo,
          title: currentAppLocalizations.accountPaid,
        ),
      );
      unawaited(
        globalState.safeRun(
          syncSubscription,
          title: currentAppLocalizations.accountSync,
        ),
      );
    } on PanelAuthExpiredException {
      if (_isCurrent(session)) await logout();
      rethrow;
    } finally {
      _purchasing = false;
    }
  }

  /// 拉取商店套餐列表；401 时刷新重试（PanelApi 内部），仍失败则登出。
  Future<List<PanelShopCover>> fetchShopCovers() async {
    if (state.status != AccountStatus.loggedIn) return const [];
    final session = _session;
    final current = state;
    try {
      final result = await PanelApi.shopCovers(
        current.baseUrl,
        current.accessToken,
        current.refreshToken,
      );
      if (!_isCurrent(session)) return const [];
      await _persistToken(session, result.accessToken);
      if (!_isCurrent(session)) return const [];
      return result.covers;
    } on PanelAuthExpiredException {
      if (session == _session) {
        await logout();
      }
      rethrow;
    }
  }

  /// 拉取封面下的在售周期商品；401 刷新重试，仍失败则登出。
  Future<List<PanelShop>> fetchShops(int coverId) async {
    if (state.status != AccountStatus.loggedIn) return const [];
    final session = _session;
    final current = state;
    try {
      final result = await PanelApi.shopsByCover(
        current.baseUrl,
        current.accessToken,
        current.refreshToken,
        coverId,
      );
      if (!_isCurrent(session)) return const [];
      await _persistToken(session, result.accessToken);
      return result.shops;
    } on PanelAuthExpiredException {
      if (session == _session) {
        await logout();
      }
      rethrow;
    }
  }

  /// 同步托管订阅。返回是否真正完成了一次同步；并发调用复用同一次在途
  /// 同步，退出登录或会话切换后的迟到结果会被丢弃并回收新建的 profile。
  Future<bool> syncSubscription() {
    final running = _syncing;
    if (running != null && _syncingSession == _session) {
      return running;
    }
    final session = _session;
    late final Future<bool> future;
    future = _sync(session).whenComplete(() {
      if (identical(_syncing, future)) {
        _syncing = null;
      }
    });
    _syncing = future;
    _syncingSession = session;
    return future;
  }

  Future<bool> _sync(int session) async {
    if (!_isCurrent(session)) return false;
    final current = state;
    try {
      final info = await PanelApi.subscriptionContent(
        current.baseUrl,
        defaultMicloudBaseUrl,
        current.accessToken,
        current.refreshToken,
      );
      if (!_isCurrent(session)) return false;
      final prefs = await SharedPreferences.getInstance();
      if (!_isCurrent(session)) return false;
      await _persistToken(session, info.accessToken);
      if (!_isCurrent(session)) return false;
      final knownIds = {
        for (final profile in ref.read(profilesProvider)) profile.id,
      };
      final id = await ref
          .read(profilesActionProvider.notifier)
          .syncManagedProfile(info.content, existingId: state.managedProfileId);
      if (!_isCurrent(session)) {
        await _recycleCreated(id, knownIds);
        return false;
      }
      if (id != state.managedProfileId) {
        state = state.copyWith(managedProfileId: id);
        await prefs.setInt(_kProfileId, id);
        if (!_isCurrent(session)) {
          // 登出先于落盘完成时，不把 profileId 留在磁盘上。
          await prefs.remove(_kProfileId);
          return false;
        }
      }
      return true;
    } on PanelAuthExpiredException {
      // 只有当前会话的过期才登出；旧会话的失败不影响新会话。
      if (session != _session) return false;
      await logout();
      rethrow;
    }
  }

  /// 会话已结束时回收本次同步新建的 profile，避免退出登录后订阅被复活。
  /// 只删本次新建且未被当前会话接管的，认领的旧 profile 交由登出清理。
  Future<void> _recycleCreated(int id, Set<int> knownIds) async {
    if (knownIds.contains(id)) return;
    if (state.managedProfileId == id) return;
    if (ref.read(profilesProvider).getProfile(id) == null) return;
    await ref.read(profilesActionProvider.notifier).deleteProfile(id);
  }

  Future<void> logout() async {
    // 先作废在途同步，再清理本机数据；迟到的同步会自我回收。
    _session++;
    final current = state;
    final id = current.managedProfileId;
    try {
      if (ref.read(isStartProvider)) {
        await ref.read(setupActionProvider.notifier).setRunning(false);
      }
    } catch (error) {
      commonPrint.log(compactError(error), logLevel: LogLevel.warning);
    }
    if (id != null) {
      try {
        await ref.read(profilesActionProvider.notifier).deleteProfile(id);
      } catch (error) {
        commonPrint.log(compactError(error), logLevel: LogLevel.warning);
      }
    }
    if (current.refreshToken.isNotEmpty) {
      unawaited(
        PanelApi.logout(
          current.baseUrl,
          current.accessToken,
          current.refreshToken,
        ),
      );
    }
    final prefs = await SharedPreferences.getInstance();
    for (final key in [_kBaseUrl, _kEmail, _kProfileId]) {
      await prefs.remove(key);
    }
    try {
      await _tokens.clear(prefs);
    } finally {
      if (ref.mounted) {
        state = const AccountState(status: AccountStatus.loggedOut);
      }
    }
    if (!ref.mounted) return;
    // 设置页等推入路由会盖在登录页之上，登出后回到根路由。
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }
}

final accountProvider = NotifierProvider<AccountController, AccountState>(
  AccountController.new,
);
