import 'dart:convert';
import 'dart:io';
import 'package:fl_clash/state.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/account/quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only ticket request has account authorization', () async {
    globalState.packageInfo = PackageInfo(
      appName: 'test',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <String, String?>{};
    Object? body;
    server.listen((request) async {
      final path = request.uri.path;
      seen[path] = request.headers.value('Authorization');
      final raw = await utf8.decoder.bind(request).join();
      if (raw.isNotEmpty) {
        body = jsonDecode(raw);
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': path.endsWith('ticket')
              ? {
                  'ticket': 'once',
                  'nodes': {'A': 7},
                }
              : true,
        }),
      );
      await request.response.close();
    });
    expect(
      await PanelApi.shareQuality('http://127.0.0.1:${server.port}', 'secret', {
        'A': 10,
        'unknown': 18,
      }),
      isTrue,
    );
    expect(seen, {'/quality/ticket': 'secret', '/quality/report': null});
    expect(body, {
      'ticket': 'once',
      'samples': {'7': 10},
    });
  });

  test('share only authorized numeric IDs, valid timings and timeouts', () {
    expect(
      qualityPayload(
        {'a': 3, 'b': 4, 'c': 5, 'd': '6', 'e': 7},
        {'a': 20, 'b': -1, 'c': -2, 'd': 3, 'e': 60001, 'private': 2},
      ),
      {'3': 20, '4': -1},
    );
    expect(
      qualityPayload(
        {for (var i = 1; i <= 150; i++) i.toString(): i},
        {for (var i = 1; i <= 150; i++) i.toString(): 10},
      ),
      hasLength(128),
    );
  });
}
