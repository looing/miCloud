import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fl_clash/account/token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_windows/flutter_secure_storage_windows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPath extends PathProviderPlatform {
  _TestPath(this.root);
  final String root;
  @override
  Future<String> getApplicationSupportPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const old = (
    access: 'sample-access-test-123',
    refresh: 'sample-refresh-test-456',
  );
  const next = (access: 'new-access', refresh: 'new-refresh');
  const api = 'https://test.invalid';
  const email = 'tester@test.invalid';
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'panel.accessToken': old.access,
      'panel.refreshToken': old.refresh,
    });
    FlutterSecureStorage.setMockInitialValues({});
  });
  test(
    'migrate, refresh, isolate server and remove the pair at logout',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final vault = TokenStore();
      expect(await vault.restore(prefs, api, email), old);
      expect(prefs.getKeys(), isEmpty);
      expect(
        await TokenStore().restore(prefs, 'https://other.invalid', email),
        isNull,
      );
      expect(
        await TokenStore().restore(prefs, api, 'someone@test.invalid'),
        isNull,
      );
      await vault.save(prefs, api, email, next);
      expect(await TokenStore().restore(prefs, api, email), next);
      await Future.wait([
        vault.save(prefs, api, email, old),
        vault.clear(prefs),
      ]);
      expect(await TokenStore().restore(prefs, api, email), isNull);
    },
  );
  test(
    'Windows DPAPI file can be reopened without storing plaintext',
    () async {
      final dir = await Directory.systemTemp.createTemp('flclash-vault-');
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final previous = PathProviderPlatform.instance;
      addTearDown(() async {
        PathProviderPlatform.instance = previous;
        await dir.delete(recursive: true);
      });
      PathProviderPlatform.instance = _TestPath(dir.path);
      FlutterSecureStorageWindows.registerWith();
      final prefs = await SharedPreferences.getInstance();
      expect(await TokenStore().restore(prefs, api, email), old);
      expect(prefs.getKeys(), isEmpty);
      final files = dir.listSync().whereType<File>();
      expect(files, isNotEmpty);
      for (final f in files) {
        final bytes = String.fromCharCodes(await f.readAsBytes());
        expect(bytes, isNot(contains(old.access)));
        expect(bytes, isNot(contains(old.refresh)));
      }
      FlutterSecureStorageWindows.registerWith();
      expect(await TokenStore().restore(prefs, api, email), old);
      await TokenStore().clear(prefs);
      expect(await TokenStore().restore(prefs, api, email), isNull);
    },
    skip: !Platform.isWindows,
  );
}
