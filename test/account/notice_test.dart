import 'dart:convert';
import 'dart:io';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  test(
    'opening notifications does not subscribe; changes and reads are authenticated',
    () async {
      globalState.packageInfo = PackageInfo(
        appName: 'test',
        packageName: 'test',
        version: '1',
        buildNumber: '1',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      server.listen((req) async {
        expect(req.headers.value('Authorization'), 'token');
        requests.add(req.uri.toString());
        final body = await utf8.decoder.bind(req).join();
        if (req.uri.path.endsWith('/options')) {
          expect(jsonDecode(body), {
            'expiry': 1,
            'depletion': 0,
            'operations': 1,
          });
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'code': 200,
            'data': req.method == 'GET' ? {'items': [], 'unread': 0} : true,
          }),
        );
        await req.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      expect((await PanelApi.notices(base, 'token'))['unread'], 0);
      expect(requests, ['/user/notices']);
      await PanelApi.notices(
        base,
        'token',
        options: {'expiry': 1, 'depletion': 0, 'operations': 1},
      );
      await PanelApi.notices(base, 'token', readId: 12);
      expect(requests, [
        '/user/notices',
        '/user/notices/options',
        '/user/notices',
        '/user/notices/read?id=12',
        '/user/notices',
      ]);
    },
  );
}
