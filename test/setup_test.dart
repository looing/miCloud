import 'package:test/test.dart';

import '../setup.dart' as setup;

void main() {
  group('setup.dart', () {
    test('parses -v as verbose mode', () {
      final results = setup.createSetupArgParser().parse(['android', '-v']);

      expect(results['verbose'], isTrue);
      expect(results.rest, ['android']);
    });

    test('accepts dev application environment', () {
      final results = setup.createSetupArgParser().parse([
        'android',
        '--env',
        'dev',
      ]);

      expect(results['env'], 'dev');
    });

    test('Flutter build environment does not depend on Core SHA256', () {
      expect(setup.createBuildEnvironment('dev'), {'APP_ENV': 'dev'});
    });

    test('remote safe mode is opt-in and excluded from stable', () {
      const flags = {'MICLOUD_MAC_SAFE_MODE': 'true'};
      expect(setup.createBuildEnvironment('pre')['SAFE_MODE'], isNull);
      expect(
        setup.createBuildEnvironment('pre', services: flags)['SAFE_MODE'],
        'true',
      );
      expect(
        setup.createBuildEnvironment('stable', services: flags)['SAFE_MODE'],
        isNull,
      );
    });

    test('stable builds require HTTPS for all three services', () {
      const services = {
        'PANEL_BASE_URL': 'https://panel.example.org',
        'MICLOUD_BASE_URL': 'https://sub.example.org',
        'PANEL_WEB_URL': 'https://web.example.org',
      };
      setup.validateReleaseServices(services);
      for (final key in services.keys) {
        for (final invalid in ['', 'http://test', 'https://a?secret=x']) {
          expect(
            () => setup.validateReleaseServices({...services, key: invalid}),
            throwsFormatException,
          );
        }
      }
    });

    test('only explicit service URLs reach each target', () {
      const services = {
        'PANEL_BASE_URL': 'https://panel.test',
        'MICLOUD_BASE_URL': 'https://api.test',
        'PANEL_WEB_URL': 'https://web.test',
      };
      expect(
        setup.createBuildEnvironment(
          'dev',
          services: {...services, 'SECRET': 'ignored'},
        ),
        {'APP_ENV': 'dev', ...services},
      );
      for (final platform in ['android', 'linux', 'windows', 'macos']) {
        expect(
          setup.createFlutterBuildArgs(platform: platform, verbose: false),
          contains('dart-define-from-file=env.json'),
        );
      }
    });

    test('omits verbose from flutter build args by default', () {
      final args = setup.createFlutterBuildArgs(
        platform: 'android',
        verbose: false,
      );

      expect(args, ['dart-define-from-file=env.json', 'split-per-abi']);
    });

    test('adds verbose to flutter build args with -v', () {
      final args = setup.createFlutterBuildArgs(
        platform: 'android',
        verbose: true,
      );

      expect(args, [
        'verbose',
        'dart-define-from-file=env.json',
        'split-per-abi',
      ]);
    });

    test('refuses to package while a native build hook is skipped', () {
      const pubspec = '''
hooks:
  user_defines:
    setup:
      build_assets: false
    rust_api:
      build_assets: true
''';

      expect(setup.packagesNotBuildingAssets(pubspec), ['setup']);
      expect(setup.packagesNotBuildingAssets('name: x\n'), isEmpty);
    });

    test('packages every Linux format on every architecture', () {
      expect(setup.createPackageTargets('linux', null), 'deb,appimage,rpm');
      expect(setup.createPackageTargets('linux', 'deb'), 'deb');
      expect(setup.createPackageTargets('macos', null), 'dmg');
    });

    test('downloads the appimagetool build matching the host', () {
      expect(setup.appImageToolArch('arm64'), 'aarch64');
      expect(setup.appImageToolArch('amd64'), 'x86_64');
    });
  });
}
