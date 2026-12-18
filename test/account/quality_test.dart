import 'dart:convert';
import 'dart:io';
import 'package:fl_clash/common/preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fl_clash/state.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/account/quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('automatic reporting defaults on and remembers opt-out', () async {
    SharedPreferences.setMockInitialValues({});
    await preferences.rebind();
    expect(await preferences.autoQuality(), isTrue);
    expect(await preferences.setAutoQuality(false), isTrue);
    await preferences.rebind();
    expect(await preferences.autoQuality(), isFalse);
  });
  test(
    'skip disabled, stale sessions and duplicate submissions; ignore network failure',
    () async {
      final reporter = QualityReporter();
      var calls = 0;
      Future<void> run(bool enabled, bool current) => reporter.report(
        enabled: () async => enabled,
        current: () => current,
        send: () async {
          calls++;
          throw const SocketException('offline');
        },
      );
      await run(false, true);
      await run(true, false);
      expect(calls, 0);
      await Future.wait([run(true, true), run(true, true)]);
      expect(calls, 1);
    },
  );

  test('local fallback, timeouts, ties and current visibility', () {
    expect(recommendNode({'B': 10, 'A': 10, 'offline': -1}, null), (
      name: 'A',
      ms: 10,
      mixed: false,
    ));
    expect(recommendNode({'offline': -1}, null), isNull);
    expect(recommendNode({'A': 12}, {}), isNull);
    expect(recommendNode({'A': 12, 'B': 22}, {'B': {}})?.name, 'B');
  });
  test('failures and slow shared latency penalize otherwise fast nodes', () {
    const local = {'fast': 30, 'steady': 70};
    expect(
      recommendNode(local, {
        'fast': {'successPercent': 70, 'averageMs': 20},
        'steady': {},
      }),
      (name: 'steady', ms: 70, mixed: true),
    );
    expect(
      recommendNode(local, {
        'fast': {'successPercent': 100, 'averageMs': 300},
        'steady': {},
      })?.name,
      'steady',
    );
    expect(
      recommendNode(local, {
        'fast': {'successPercent': -1},
        'steady': {},
      })?.name,
      'fast',
    );
    expect(
      recommendNode(
        {'A': 10, 'B': 800},
        {
          'A': {'successPercent': 0},
          'B': {'successPercent': 100, 'averageMs': 1},
        },
      )?.name,
      'A',
    );
  });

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
      if (path == '/quality/summary') {
        expect(request.method, 'GET');
        expect(request.uri.query, isEmpty);
        expect(request.headers.value('Authorization'), 'secret');
        expect(await utf8.decoder.bind(request).join(), isEmpty);
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': 200,
            'data': {
              'A': {'successPercent': 90},
            },
          }),
        );
        await request.response.close();
        return;
      }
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
      }, stillEnabled: () async => false),
      isFalse,
    );
    expect(seen, {'/quality/ticket': 'secret'});
    expect(body, isNull);
    expect(
      await PanelApi.shareQuality('http://127.0.0.1:${server.port}', 'secret', {
        'A': 10,
        'unknown': 18,
      }),
      isTrue,
    );
    expect(
      await PanelApi.qualitySummary(
        'http://127.0.0.1:${server.port}',
        'secret',
      ),
      {
        'A': {'successPercent': 90},
      },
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
