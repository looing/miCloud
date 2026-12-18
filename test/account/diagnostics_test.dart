import 'dart:async';
import 'package:fl_clash/account/diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'reports only fixed labels and states after timeout or failure',
    () async {
      final results = await runChecks({
        'DNS': () async => true,
        'API': () async => throw Exception('secret-token'),
        'test': () => Completer<bool>().future,
      }, timeout: const Duration(milliseconds: 5));
      expect(diagnosticLines({...results, 'core': null}), [
        'DNS: ✓',
        'API: ✗',
        'test: ✗',
        'core: —',
      ]);
    },
  );
}
