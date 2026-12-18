import 'package:fl_clash/common/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/preferences.dart';

void main() {
  test('release cohort persists and invalid values are replaced', () async {
    await mockPreferences({'micloud.rolloutBucket': 120});
    final bucket = await preferences.rolloutBucket();
    expect(bucket, inInclusiveRange(0, 99));
    await preferences.rebind();
    expect(await preferences.rolloutBucket(), bucket);
    await mockPreferences({'micloud.rolloutBucket': 0});
    expect(await preferences.rolloutBucket(), 0);
  });
}
