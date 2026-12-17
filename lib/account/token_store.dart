import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef SessionTokens = ({String access, String refresh});

class TokenStore {
  static const key = 'micloud.session.v1';
  static const _legacyAccess = 'panel.accessToken';
  static const _legacyRefresh = 'panel.refreshToken';
  final FlutterSecureStorage _storage;
  Future<void> _last = Future.value();

  TokenStore([
    this._storage = const FlutterSecureStorage(
      // Ad-hoc builds use the login keychain without a provisioned access group.
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
      wOptions: WindowsOptions(useBackwardCompatibility: false),
    ),
  ]);

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _last.then((_) => task());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _clean(SharedPreferences prefs) async {
    for (final name in [_legacyAccess, _legacyRefresh]) {
      if (prefs.containsKey(name) && !await prefs.remove(name)) {
        throw StateError('Session migration incomplete');
      }
    }
  }

  Future<void> _write(String base, String email, SessionTokens pair) async {
    final value = jsonEncode({
      'base': base,
      'email': email,
      'access': pair.access,
      'refresh': pair.refresh,
    });
    await _storage.write(key: key, value: value);
    if (await _storage.read(key: key) != value) {
      throw StateError('Secure storage unavailable');
    }
  }

  Future<SessionTokens?> restore(
    SharedPreferences prefs,
    String base,
    String email,
  ) => _serial(() async {
    if (base.isEmpty || email.isEmpty) return null;
    final raw = await _storage.read(key: key);
    if (raw != null) {
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      await _clean(prefs);
      if (saved['base'] != base || saved['email'] != email) return null;
      return (
        access: saved['access'] as String,
        refresh: saved['refresh'] as String,
      );
    }
    final refresh = prefs.getString(_legacyRefresh) ?? '';
    if (refresh.isEmpty) {
      await _clean(prefs);
      return null;
    }
    final pair = (
      access: prefs.getString(_legacyAccess) ?? '',
      refresh: refresh,
    );
    await _write(base, email, pair);
    await _clean(prefs);
    return pair;
  });

  Future<void> save(
    SharedPreferences prefs,
    String base,
    String email,
    SessionTokens pair,
  ) => _serial(() async {
    await _write(base, email, pair);
    await _clean(prefs);
  });

  Future<void> clear(SharedPreferences prefs) => _serial(() async {
    await _clean(prefs);
    await _storage.delete(key: key);
  });
}
