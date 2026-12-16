import 'dart:convert';
import 'dart:io';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  test('desktop, emulator and build endpoints', () {
    expect(
      serviceUrl('', 8080, debug: true, android: true),
      'http://10.0.2.2:8080',
    );
    expect(
      serviceUrl('', 2002, debug: true, android: false),
      'http://localhost:2002',
    );
    expect(
      serviceUrl('api.test:443/', 8080, debug: false, android: false),
      'https://api.test:443',
    );
    for (final bad in [
      '',
      'http://api.test',
      'ftp://api.test',
      'https://x@api.test',
      'https://api.test?q=x',
    ]) {
      expect(
        () => serviceUrl(bad, 8080, debug: false, android: false),
        throwsFormatException,
      );
    }
  });
  test(
    'login, expired purchase, order history, password change and sign out',
    () async {
      globalState.packageInfo = PackageInfo(
        appName: 'test',
        packageName: 'test',
        version: '1',
        buildNumber: '1',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      final ids = <String>[];
      final paths = <String>[];
      server.listen((req) async {
        final path = req.uri.path;
        final body = await utf8.decoder.bind(req).join();
        paths.add(path);
        Object? data;
        final auth = req.headers.value('Authorization');
        if (path == '/auth/login/sys') {
          expect(jsonDecode(body)['email'], 'test@example.test');
          data = {'accessToken': 'old', 'refreshToken': 'ref+1'};
        } else if (path == '/auth/refresh' || path == '/auth/logout') {
          expect(req.method, 'POST');
          expect(req.uri.query, isEmpty);
          expect(Uri.splitQueryString(body)['refreshToken'], 'ref+1');
          data = {'accessToken': 'fresh'};
        } else if (path == '/slin/user') {
          expect(auth, 'fresh');
          expect(req.uri.query, isEmpty);
          expect(req.headers.value('User-Agent'), startsWith('miWhite/'));
          req.response.write('proxies: []');
          await req.response.close();
          return;
        } else if (path == '/bought/buy') {
          expect(req.method, 'POST');
          ids.add(req.uri.queryParameters['requestId']!);
          if (auth == 'old') req.response.statusCode = 401;
        } else if (path == '/bought/list') {
          expect(auth, 'fresh');
          expect(req.uri.queryParameters['current'], '2');
          data = {
            'records': [
              {
                'id': 12,
                'shopName': 'Plan',
                'status': 'using',
                'price': '8.50',
                'datetime': 1700000000000,
              },
            ],
          };
        } else if (path == '/user/updatePasswd') {
          expect(jsonDecode(body), {
            'oldPasswd': 'old-test',
            'newPasswd': 'new-test',
          });
          data = true;
        } else {
          fail(path);
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'code': 200, 'data': data}));
        await req.response.close();
      });
      final auth = await PanelApi.login(base, 'test@example.test', 'sample');
      final fresh = await PanelApi.buy(
        base,
        auth.accessToken,
        auth.refreshToken,
        1,
      );
      expect(ids, hasLength(2));
      expect(ids.first, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(ids.last, ids.first);
      final sub = await PanelApi.subscriptionContent(
        base,
        base,
        fresh!,
        auth.refreshToken,
      );
      expect(sub.content, 'proxies: []');
      final order = (await PanelApi.orders(base, fresh, 2)).single;
      expect(order.price, 8.5);
      expect(order.status, 'using');
      await PanelApi.changePassword(base, fresh, 'old-test', 'new-test');
      await PanelApi.logout(base, fresh, auth.refreshToken);
      expect(paths.last, '/auth/logout');
    },
  );
}
