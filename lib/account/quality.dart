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
