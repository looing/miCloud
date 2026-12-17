import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/account/passkey_session.dart';
import 'package:fl_clash/common/client_version.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  test('version uses the build stamp and a single v', () {
    expect(
      clientVersion('0.0.1', buildId: '20261217-01'),
      'v0.0.1（20261217-01）',
    );
    expect(clientVersion('v0.0.1', buildId: ''), 'v0.0.1');
  });
  test('email code, byte quotas and browser passkey handoff', () async {
    globalState.packageInfo = PackageInfo(
      appName: 'test',
      packageName: 'test',
      version: '1',
      buildNumber: '1',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    const email = 'a+b@example.test';
    const signed = '{"type":"public-key","response":{}}';
    String? id;
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      Object? data;
      switch (req.uri.path) {
        case '/auth/codeLogin':
          expect(req.uri.queryParameters['email'], email);
        case '/auth/login/code':
          expect(jsonDecode(body), {'email': email, 'code': 'A01b23'});
          data = {'accessToken': 'a', 'refreshToken': 'r'};
        case '/user/trafficInfo':
          data = {'leftTrafficGB': '1610612736', 'totalTrafficGB': 2147483648};
        case '/auth/passkey/startAssertion':
          id = req.uri.queryParameters['assertionId'];
          data = jsonEncode({
            'publicKey': {'rpId': 'panel.test', 'challenge': 'abcdefgh'},
          });
        case '/auth/login/passkey':
          expect(jsonDecode(body), {
            'assertionId': id,
            'domain': 'panel.test',
            'publicKeyCredential': signed,
          });
          data = {'accessToken': 'b', 'refreshToken': 'r'};
        default:
          fail(req.uri.path);
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'code': 200, 'data': data}));
      await req.response.close();
    });
    await PanelApi.sendLoginCode(base, email);
    expect((await PanelApi.codeLogin(base, email, 'A01b23')).accessToken, 'a');
    final quota = await PanelApi.trafficInfo(base, 'a', 'r');
    expect(quota.left, 1.5);
    expect(quota.total, 2);
    const web = 'https://panel.test';
    final result = await PasskeySession().run(
      base,
      web,
      open: (page) async {
        expect(page.path, '/micloud-passkey.html');
        final params = Uri.splitQueryString(page.fragment);
        expect(params['challenge'], 'abcdefgh');
        final client = HttpClient();
        try {
          Future<int> post(String origin) async {
            final req = await client.post(
              '127.0.0.1',
              int.parse(params['port']!),
              '/callback/${params["state"]}',
            );
            final payload = utf8.encode(
              Uri(queryParameters: {'credential': signed}).query,
            );
            req.headers.set('Origin', origin);
            req.headers.contentType = ContentType(
              'application',
              'x-www-form-urlencoded',
            );
            req.contentLength = payload.length;
            req.add(payload);
            final res = await req.close();
            await res.drain<void>();
            return res.statusCode;
          }

          expect(await post('https://other.test'), 403);
          expect(await post(web), 200);
        } finally {
          client.close(force: true);
        }
        return true;
      },
    );
    expect(
      (await PanelApi.passkeyLogin(
        base,
        result!.assertionId,
        result.domain,
        result.credential,
      )).accessToken,
      'b',
    );
    final session = PasskeySession();
    expect(
      await session.run(
        base,
        web,
        open: (_) async {
          session.cancel();
          return true;
        },
      ),
      isNull,
    );
  });
}
