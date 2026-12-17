import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/common/exception.dart';
import 'package:url_launcher/url_launcher.dart';

typedef PasskeyResult = ({
  String assertionId,
  String domain,
  String credential,
});

String _nonce() {
  final random = Random.secure();
  return base64Url
      .encode(List.generate(32, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

/// The browser uses the Panel website's WebAuthn origin. Only the signed
/// assertion crosses loopback. The app exchanges it directly with Panel.
class PasskeySession {
  final _result = Completer<String?>();
  final _state = _nonce();
  final _id = _nonce();

  void cancel() {
    if (!_result.isCompleted) _result.complete(null);
  }

  Future<PasskeyResult?> run(
    String api,
    String website, {
    Future<bool> Function(Uri)? open,
  }) async {
    final web = Uri.parse(website);
    if (web.scheme != 'https' &&
        !(web.scheme == 'http' && web.host == 'localhost')) {
      throw const MessageException('通行密钥需要 HTTPS 面板网站或本机 localhost');
    }
    final options = jsonDecode(await PanelApi.startPasskey(api, _id, web.host));
    final key = options is Map ? options['publicKey'] : null;
    if (key is! Map ||
        key['challenge'] is! String ||
        (key['rpId'] != null && key['rpId'] != web.host)) {
      throw const MessageException('通行密钥验证域名或请求无效');
    }
    if (_result.isCompleted) return null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final port = server.port;
      server.listen(
        (request) => unawaited(_receive(request, web.origin, port)),
      );
      final page = web.replace(
        path: '${web.path}/micloud-passkey.html',
        fragment: Uri(
          queryParameters: {
            'state': _state,
            'port': '$port',
            'challenge': key['challenge'] as String,
          },
        ).query,
      );
      if (_result.isCompleted) return null;
      final opened =
          await (open?.call(page) ??
              launchUrl(page, mode: LaunchMode.externalApplication));
      if (!opened) throw const MessageException('无法打开系统浏览器');
      final credential = await _result.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () => throw const MessageException('验证超时，请重新登录'),
      );
      if (credential == null) return null;
      return (assertionId: _id, domain: web.host, credential: credential);
    } finally {
      cancel();
      await server.close(force: true);
    }
  }

  Future<void> _receive(HttpRequest request, String origin, int port) async {
    final res = request.response;
    String? credential;
    var accepted = false;
    try {
      if (_result.isCompleted ||
          request.method != 'POST' ||
          request.headers.host != '127.0.0.1' ||
          request.headers.port != port ||
          request.uri.path != '/callback/$_state' ||
          request.headers.value('origin') != origin ||
          request.headers.contentType?.mimeType !=
              'application/x-www-form-urlencoded' ||
          request.contentLength < 1 ||
          request.contentLength > 32768) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      final body = await utf8.decoder
          .bind(request)
          .join()
          .timeout(const Duration(seconds: 5));
      final fields = Uri.splitQueryString(body);
      credential = fields['credential'];
      if (credential != null) {
        final data = jsonDecode(credential);
        if (data is! Map ||
            data['type'] != 'public-key' ||
            data['response'] is! Map) {
          throw const FormatException();
        }
      } else if (fields['cancel'] != '1') {
        throw const FormatException();
      }
      accepted = true;
      res.headers.set('Cache-Control', 'no-store');
      res.headers.set('Content-Security-Policy', "default-src 'none'");
      res.headers.contentType = ContentType('text', 'plain', charset: 'utf-8');
      res.write(credential == null ? '已取消，请返回米白云。' : '验证结果已提交，请返回米白云查看登录结果。');
    } catch (_) {
      res.statusCode = HttpStatus.badRequest;
    } finally {
      try {
        await res.close();
      } on IOException {
        // The browser may have already returned to the client.
      }
      if (accepted && !_result.isCompleted) _result.complete(credential);
    }
  }
}
