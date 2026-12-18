import 'dart:async';

Future<Map<String, bool?>> runChecks(
  Map<String, Future<bool> Function()> checks, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final rows = await Future.wait(
    checks.entries.map((entry) async {
      try {
        return MapEntry(entry.key, await entry.value().timeout(timeout));
      } on Object {
        return MapEntry(entry.key, false);
      }
    }),
  );
  return Map.fromEntries(rows);
}

Iterable<String> diagnosticLines(Map<String, bool?> results) =>
    results.entries.map(
      (e) =>
          '${e.key}: ${switch (e.value) {
            true => "✓",
            false => "✗",
            null => "—",
          }}',
    );
