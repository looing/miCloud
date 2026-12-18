Map<String, int> qualityPayload(
  Map<dynamic, dynamic> nodes,
  Map<String, int> samples,
) {
  final result = <String, int>{};
  for (final entry in samples.entries) {
    final id = nodes[entry.key];
    if (id is int && id > 0 && entry.value >= -1 && entry.value <= 60000) {
      result[id.toString()] = entry.value;
      if (result.length == 128) break;
    }
  }
  return result;
}

/// A null summary means the panel was unavailable. An empty summary means
/// the account currently has no eligible nodes.
({String name, int ms, bool mixed})? recommendNode(
  Map<String, int> measured,
  Map<String, dynamic>? summary,
) {
  final candidates = <({String name, int ms, double score})>[];
  var mixed = false;
  for (final entry in measured.entries) {
    final name = entry.key;
    final ms = entry.value;
    if (ms < 0 ||
        ms > 60000 ||
        name.isEmpty ||
        (summary != null && !summary.containsKey(name))) {
      continue;
    }
    var score = ms.toDouble();
    final hint = summary?[name];
    if (hint is Map) {
      final rate = hint['successPercent'];
      final avg = hint['averageMs'];
      if (rate is int && rate >= 0 && rate <= 100) {
        mixed = true;
        if (avg is int && avg >= 0 && avg <= 60000) {
          score += ((avg - ms) * 0.25).clamp(-100.0, 100.0);
        }
        score += (100 - rate) * 4;
      }
    }
    candidates.add((name: name, ms: ms, score: score));
  }
  candidates.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    if (byScore != 0) return byScore;
    final byDelay = a.ms.compareTo(b.ms);
    return byDelay != 0 ? byDelay : a.name.compareTo(b.name);
  });
  if (candidates.isEmpty) return null;
  final best = candidates.first;
  return (name: best.name, ms: best.ms, mixed: mixed);
}

class QualityReporter {
  final _clock = Stopwatch()..start();
  Duration? _last;
  Future<void> report({
    required Future<bool> Function() enabled,
    required bool Function() current,
    required Future<void> Function() send,
  }) async {
    try {
      if (!await enabled() || !current()) return;
      final now = _clock.elapsed;
      final last = _last;
      if (last != null && now - last < const Duration(minutes: 5)) {
        return;
      }
      _last = now;
      await send();
    } on Object {
      // Never block testing or retry failed background submissions.
    }
  }
}
