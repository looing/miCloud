String clientVersion(
  String version, {
  String buildId = const String.fromEnvironment('MICLOUD_BUILD_ID'),
}) {
  final name = version.startsWith('v') ? version : 'v$version';
  return buildId.isEmpty ? name : '$name（$buildId）';
}
