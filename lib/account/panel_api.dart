import 'dart:io';
import 'dart:math';

import 'package:fl_clash/account/quality.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

String serviceUrl(
  String value,
  int port, {
  required bool debug,
  required bool android,
}) {
  if (value.trim().isEmpty && debug) {
    final host = android ? '10.0.2.2' : 'localhost';
    return 'http://$host:$port';
  }
  final url = PanelApi.normalizeBaseUrl(value);
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !(uri.scheme == 'https' || debug && uri.scheme == 'http')) {
    throw const FormatException('Invalid service URL');
  }
  return url;
}

String _endpoint(String value, int port) {
  try {
    return serviceUrl(
      value,
      port,
      debug: kDebugMode,
      android: Platform.isAndroid,
    );
  } on FormatException {
    throw MessageException(currentAppLocalizations.accountEndpoint);
  }
}

String get defaultPanelBaseUrl =>
    _endpoint(const String.fromEnvironment('PANEL_BASE_URL'), 8080);
String get defaultMicloudBaseUrl =>
    _endpoint(const String.fromEnvironment('MICLOUD_BASE_URL'), 2002);
String get defaultPanelWebUrl =>
    _endpoint(const String.fromEnvironment('PANEL_WEB_URL'), 9527);

/// 客户端统一 UA：miWhite/版本号。
String get panelUserAgent => 'miWhite/${globalState.packageInfo.version}';

/// 套餐购买记录。
class PanelBought {
  const PanelBought({
    required this.id,
    required this.shopName,
    required this.price,
    required this.datetime,
    this.status = '',
  });

  final int id;
  final String shopName;
  final double price;
  final DateTime? datetime;
  final String status;

  factory PanelBought.fromJson(Map<String, dynamic> json) {
    final rawTime = json['datetime'];
    return PanelBought(
      id: (json['id'] as num?)?.toInt() ?? 0,
      shopName: json['shopName']?.toString() ?? '',
      price: double.tryParse(json['price'].toString()) ?? 0,
      status: json['status']?.toString().toLowerCase() ?? '',
      datetime: rawTime is num
          ? DateTime.fromMillisecondsSinceEpoch(rawTime.toInt())
          : DateTime.tryParse(rawTime?.toString() ?? ''),
    );
  }
}

/// 在售周期商品。
class PanelShop {
  const PanelShop({
    required this.id,
    required this.name,
    required this.price,
    required this.expire,
    required this.bandwidth,
    required this.speedLimit,
  });

  final int id;
  final String name;
  final double price;
  final int expire;
  final int bandwidth;
  final int speedLimit;

  factory PanelShop.fromJson(Map<String, dynamic> json) {
    final content = json['content'];
    final map = content is Map<String, dynamic> ? content : const {};
    return PanelShop(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      price: double.tryParse(json['price'].toString()) ?? 0,
      expire: (map['expire'] as num?)?.toInt() ?? 0,
      bandwidth: (map['bandwidth'] as num?)?.toInt() ?? 0,
      speedLimit: (map['speedLimit'] as num?)?.toInt() ?? 0,
    );
  }

  String get cycleLabel => switch (expire) {
    0 => '永久',
    30 => '月付',
    90 => '季付',
    180 => '半年付',
    360 => '年付',
    _ => '$expire 天',
  };
}

/// 商店套餐封面（/shopCover/listByCategory）。
class PanelShopCover {
  final int coverId;
  final String shopName;
  final bool hot;
  final double price;
  final String category;
  final int bandwidth;
  final int speedLimit;
  final List<({String name, bool support})> features;

  const PanelShopCover({
    this.coverId = 0,
    this.shopName = '',
    this.hot = false,
    this.price = 0,
    this.category = '',
    this.bandwidth = 0,
    this.speedLimit = 0,
    this.features = const [],
  });

  factory PanelShopCover.fromJson(Map<String, dynamic> json) {
    final rawFeatures = json['features'];
    return PanelShopCover(
      coverId: json['coverId'] is num ? (json['coverId'] as num).toInt() : 0,
      shopName: json['shopName']?.toString() ?? '',
      hot: json['hot'] == true,
      price: switch (json['price']) {
        final num value => value.toDouble(),
        final String text => double.tryParse(text) ?? 0,
        _ => 0,
      },
      category: json['category']?.toString() ?? '',
      bandwidth: json['bandwidth'] is num
          ? (json['bandwidth'] as num).toInt()
          : 0,
      speedLimit: json['speedLimit'] is num
          ? (json['speedLimit'] as num).toInt()
          : 0,
      features: [
        if (rawFeatures is List)
          for (final item in rawFeatures)
            if (item is Map)
              (
                name: item['name']?.toString() ?? '',
                support: item['support'] == true,
              ),
      ],
    );
  }
}

/// panel 用户信息：头像、套餐剩余流量/到期时间与钱包余额。
class PanelUserInfo {
  final String username;
  final String email;
  final String avatar;
  final int grade;
  final String leftTrafficGb;
  final DateTime? gradeExpire;
  final double money;

  const PanelUserInfo({
    this.username = '',
    this.email = '',
    this.avatar = '',
    this.grade = 0,
    this.leftTrafficGb = '',
    this.gradeExpire,
    this.money = 0,
  });

  factory PanelUserInfo.fromJson(Map<String, dynamic> json) {
    final expire = json['gradeExpire'];
    return PanelUserInfo(
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      grade: json['grade'] is num ? (json['grade'] as num).toInt() : 0,
      leftTrafficGb: json['leftTrafficGb']?.toString() ?? '',
      gradeExpire: switch (expire) {
        final num millis => DateTime.fromMillisecondsSinceEpoch(millis.toInt()),
        final String text => DateTime.tryParse(text),
        _ => null,
      },
      money: switch (json['money']) {
        final num value => value.toDouble(),
        final String text => double.tryParse(text) ?? 0,
        _ => 0,
      },
    );
  }
}

/// panel 的认证失败：业务码 401/40101/40102 或 HTTP 401，刷新也救不回来。
final class PanelAuthExpiredException implements Exception {
  const PanelAuthExpiredException();

  @override
  String toString() => '登录已过期，请重新登录';
}

typedef LoginTokens = ({String accessToken, String refreshToken});

/// panel 后端接口。响应统一为 JsonRsp{code, msg, data}，HTTP 多为 200，
/// 成败看业务码；鉴权头直接放 accessToken，没有 Bearer 前缀。
class PanelApi {
  static Future<Map<String, dynamic>> notices(
    String base,
    String token, {
    Map<String, int>? options,
    int? readId,
  }) async {
    final url = '$base/user/notices';
    if (options != null) {
      await _requestData(
        'POST',
        '$url/options',
        accessToken: token,
        body: options,
      );
    } else if (readId != null) {
      await _requestData(
        'POST',
        '$url/read',
        accessToken: token,
        query: {'id': readId},
      );
    }
    return _request('GET', url, accessToken: token);
  }

  static Future<Map<String, dynamic>?> qualitySummary(
    String url,
    String token,
  ) async {
    try {
      final data = await _requestData(
        'GET',
        '${normalizeBaseUrl(url)}/quality/summary',
        accessToken: token,
      ).timeout(const Duration(seconds: 3));
      return data is Map<String, dynamic> ? data : null;
    } on Object {
      return null;
    }
  }

  static Future<bool> shareQuality(
    String url,
    String accessToken,
    Map<String, int> samples, {
    Future<bool> Function()? stillEnabled,
  }) async {
    final base = normalizeBaseUrl(url);
    final data = await _request(
      'POST',
      '$base/quality/ticket',
      accessToken: accessToken,
    );
    final nodes = data['nodes'];
    final ticket = data['ticket'];
    if (nodes is! Map || ticket is! String || ticket.isEmpty) return false;
    final values = qualityPayload(nodes, samples);
    if (values.isEmpty || (stillEnabled != null && !await stillEnabled())) {
      return false;
    }
    return await _requestData(
          'POST',
          '$base/quality/report',
          body: {'ticket': ticket, 'samples': values},
        ) ==
        true;
  }

  PanelApi._();

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      followRedirects: false,
      receiveTimeout: const Duration(seconds: 30),
      headers: {'User-Agent': panelUserAgent},
    ),
  );

  static String normalizeBaseUrl(String value) {
    var url = value.trim();
    if (url.isEmpty) return url;
    if (!url.contains('://')) {
      url = 'https://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  static Future<LoginTokens> login(
    String baseUrl,
    String email,
    String password,
  ) => _authenticate(baseUrl, 'sys', {'email': email, 'password': password});

  static Future<void> sendLoginCode(String baseUrl, String email) async {
    await _requestData(
      'GET',
      '$baseUrl/auth/codeLogin',
      query: {'email': email},
    );
  }

  static Future<LoginTokens> codeLogin(
    String baseUrl,
    String email,
    String code,
  ) => _authenticate(baseUrl, 'code', {'email': email, 'code': code});

  static Future<String> startPasskey(
    String baseUrl,
    String assertionId,
    String domain,
  ) async {
    final options = await _requestData(
      'GET',
      '$baseUrl/auth/passkey/startAssertion',
      query: {'assertionId': assertionId, 'domain': domain},
    );
    if (options is! String) throw const MessageException('通行密钥请求无效');
    return options;
  }

  static Future<LoginTokens> passkeyLogin(
    String baseUrl,
    String assertionId,
    String domain,
    String credential,
  ) => _authenticate(baseUrl, 'passkey', {
    'assertionId': assertionId,
    'domain': domain,
    'publicKeyCredential': credential,
  });

  static Future<LoginTokens> _authenticate(
    String baseUrl,
    String method,
    Map<String, String> body,
  ) async {
    final data = await _request(
      'POST',
      '$baseUrl/auth/login/$method',
      body: body,
    );
    final access = data['accessToken'];
    final refresh = data['refreshToken'];
    if (access is! String ||
        refresh is! String ||
        access.isEmpty ||
        refresh.isEmpty) {
      throw const MessageException('登录未完成，请检查账号验证状态');
    }
    return (accessToken: access, refreshToken: refresh);
  }

  static Future<String> refresh(String baseUrl, String refreshToken) async {
    final data = await _request(
      'POST',
      '$baseUrl/auth/refresh',
      body: Uri(queryParameters: {'refreshToken': refreshToken}).query,
    );
    return data['accessToken'] as String;
  }

  /// 拉取订阅内容（miCloud Gateway /slin/user，校验用户 token）。
  /// accessToken 过期时用 refreshToken 续期重试一次，
  /// 续期得到的新 accessToken 一并返回，由调用方持久化。
  static Future<({String content, String? accessToken})> subscriptionContent(
    String baseUrl,
    String subscriptionBase,
    String accessToken,
    String refreshToken,
  ) async {
    Future<String> fetch(String token) async {
      final response = await _dio.get<String>(
        '$subscriptionBase/slin/user',
        options: Options(
          headers: {'Authorization': token},
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if (response.statusCode == 401) {
        throw const PanelAuthExpiredException();
      }
      final data = response.data;
      if (response.statusCode != 200 || data == null || data.isEmpty) {
        throw const MessageException('订阅内容为空');
      }
      return data;
    }

    try {
      return (content: await fetch(accessToken), accessToken: null);
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      return (content: await fetch(fresh), accessToken: fresh);
    }
  }

  /// 流量用量（GB）：剩余/总量。
  static Future<({double left, double total, String? accessToken})> trafficInfo(
    String baseUrl,
    String accessToken,
    String refreshToken,
  ) async {
    try {
      final data = await _request(
        'GET',
        '$baseUrl/user/trafficInfo',
        accessToken: accessToken,
      );
      final t = _traffic(data);
      return (left: t.left, total: t.total, accessToken: null);
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      final data = await _request(
        'GET',
        '$baseUrl/user/trafficInfo',
        accessToken: fresh,
      );
      final t = _traffic(data);
      return (left: t.left, total: t.total, accessToken: fresh);
    }
  }

  static ({double left, double total}) _traffic(Map<String, dynamic> data) {
    // Panel 的历史字段以 GB 结尾，但 /user/trafficInfo 返回原始字节。
    double gb(String key) {
      final bytes = num.tryParse(data[key].toString());
      if (bytes == null || !bytes.isFinite) {
        throw const FormatException('Invalid traffic');
      }
      return max(0, bytes) / (1024 * 1024 * 1024);
    }

    return (left: gb('leftTrafficGB'), total: gb('totalTrafficGB'));
  }

  /// 当前套餐剩余天数（-1 表示长期有效）。
  static Future<({int leftDay, String? accessToken})> planLeftDay(
    String baseUrl,
    String accessToken,
    String refreshToken,
  ) async {
    try {
      final data = await _request(
        'GET',
        '$baseUrl/bought/planInfo',
        accessToken: accessToken,
      );
      return (
        leftDay: (data['leftDay'] as num?)?.toInt() ?? -1,
        accessToken: null,
      );
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      final data = await _request(
        'GET',
        '$baseUrl/bought/planInfo',
        accessToken: fresh,
      );
      return (
        leftDay: (data['leftDay'] as num?)?.toInt() ?? -1,
        accessToken: fresh,
      );
    }
  }

  /// 未使用（待生效）套餐列表。
  static Future<({List<PanelBought> plans, String? accessToken})> unusedPlans(
    String baseUrl,
    String accessToken,
    String refreshToken,
  ) async {
    Future<List<PanelBought>> parse(String token) async {
      final data = await _request(
        'GET',
        '$baseUrl/bought/list',
        query: {'valid': 'true'},
        accessToken: token,
      );
      final records = data['records'];
      return [
        if (records is List)
          for (final item in records)
            if (item is Map<String, dynamic> && item['status'] == 'no_use')
              PanelBought.fromJson(item),
      ];
    }

    try {
      return (plans: await parse(accessToken), accessToken: null);
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      return (plans: await parse(fresh), accessToken: fresh);
    }
  }

  /// 封面下的在售周期商品。
  static Future<({List<PanelShop> shops, String? accessToken})> shopsByCover(
    String baseUrl,
    String accessToken,
    String refreshToken,
    int coverId,
  ) async {
    Future<List<PanelShop>> parse(String token) async {
      final data = await _requestData(
        'GET',
        '$baseUrl/shop/listByCoverId',
        query: {'coverId': '$coverId'},
        accessToken: token,
      );
      return [
        if (data is List)
          for (final item in data)
            if (item is Map<String, dynamic>) PanelShop.fromJson(item),
      ];
    }

    try {
      return (shops: await parse(accessToken), accessToken: null);
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      return (shops: await parse(fresh), accessToken: fresh);
    }
  }

  /// 下单（钱包余额足够时直接成交）。
  static Future<String?> buy(
    String baseUrl,
    String accessToken,
    String refreshToken,
    int shopId,
  ) async {
    final random = Random.secure();
    final requestId = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    Future<void> call(String token) => _request(
      'POST',
      '$baseUrl/bought/buy',
      query: {
        'shopId': '$shopId',
        'requestId': requestId,
        'coupon': '',
        'autoRenew': 'false',
        'instanceActive': 'false',
      },
      accessToken: token,
    );
    try {
      await call(accessToken);
      return null;
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      await call(fresh);
      return fresh;
    }
  }

  /// 取账号信息。accessToken 过期时同 [subscribeInfo] 一样刷新重试一次。
  static Future<({PanelUserInfo info, String? accessToken})> userInfo(
    String baseUrl,
    String accessToken,
    String refreshToken,
  ) async {
    try {
      final data = await _request(
        'GET',
        '$baseUrl/user/info',
        accessToken: accessToken,
      );
      return (info: PanelUserInfo.fromJson(data), accessToken: null);
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      final data = await _request(
        'GET',
        '$baseUrl/user/info',
        accessToken: fresh,
      );
      return (info: PanelUserInfo.fromJson(data), accessToken: fresh);
    }
  }

  /// 商店套餐列表。accessToken 过期时同 [subscribeInfo] 一样刷新重试一次。
  static Future<({List<PanelShopCover> covers, String? accessToken})>
  shopCovers(String baseUrl, String accessToken, String refreshToken) async {
    try {
      final data = await _requestData(
        'GET',
        '$baseUrl/shopCover/listByCategory',
        accessToken: accessToken,
      );
      return (covers: _parseCovers(data), accessToken: null);
    } on PanelAuthExpiredException {
      final fresh = await refresh(baseUrl, refreshToken);
      final data = await _requestData(
        'GET',
        '$baseUrl/shopCover/listByCategory',
        accessToken: fresh,
      );
      return (covers: _parseCovers(data), accessToken: fresh);
    }
  }

  static List<PanelShopCover> _parseCovers(Object? data) {
    return [
      if (data is List)
        for (final item in data)
          if (item is Map<String, dynamic>) PanelShopCover.fromJson(item),
    ];
  }

  static Future<List<PanelBought>> orders(
    String baseUrl,
    String token,
    int page,
  ) async {
    final data = await _request(
      'GET',
      '$baseUrl/bought/list',
      query: {'size': 20, 'current': page},
      accessToken: token,
    );
    final records = data['records'];
    if (records is! List) throw const FormatException('Invalid order page');
    return records
        .whereType<Map<String, dynamic>>()
        .map(PanelBought.fromJson)
        .toList();
  }

  static Future<void> changePassword(
    String baseUrl,
    String token,
    String old,
    String password,
  ) async {
    await _requestData(
      'POST',
      '$baseUrl/user/updatePasswd',
      body: {'oldPasswd': old, 'newPasswd': password},
      accessToken: token,
    );
  }

  static Future<void> logout(
    String baseUrl,
    String accessToken,
    String refreshToken,
  ) async {
    try {
      await _request(
        'POST',
        '$baseUrl/auth/logout',
        body: Uri(queryParameters: {'refreshToken': refreshToken}).query,
        accessToken: accessToken,
      );
    } catch (_) {
      // 登出只是通知后端，失败不阻塞本地清理。
    }
  }

  static Future<Map<String, dynamic>> _request(
    String method,
    String url, {
    Object? body,
    Map<String, dynamic>? query,
    String? accessToken,
  }) async {
    final data = await _requestData(
      method,
      url,
      body: body,
      query: query,
      accessToken: accessToken,
    );
    return data is Map<String, dynamic> ? data : const <String, dynamic>{};
  }

  /// 返回 JsonRsp.data 的原始值（对象或数组）。
  static Future<Object?> _requestData(
    String method,
    String url, {
    Object? body,
    Map<String, dynamic>? query,
    String? accessToken,
  }) async {
    try {
      final response = await _dio.request<Object?>(
        url,
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          contentType: body is String
              ? Headers.formUrlEncodedContentType
              : null,
          headers: accessToken == null ? null : {'Authorization': accessToken},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if (response.statusCode == 401) {
        throw const PanelAuthExpiredException();
      }
      final data = response.data;
      if (data is! Map) {
        throw const MessageException('服务器响应异常');
      }
      final code = data['code'];
      if (code == 200) {
        return data['data'];
      }
      if (code == 401 || code == 40101 || code == 40102) {
        throw const PanelAuthExpiredException();
      }
      throw MessageException(data['msg'] as String? ?? '请求失败');
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw const PanelAuthExpiredException();
      }
      rethrow;
    }
  }
}
