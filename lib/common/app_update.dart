import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:flutter/foundation.dart' show kReleaseMode, visibleForTesting;
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart';

const updateChannel = String.fromEnvironment(
  'UPDATE_CHANNEL',
  defaultValue: 'stable',
);

typedef UpdateTarget = ({String platform, String arch, String format});

UpdateTarget updateTarget(Abi abi) {
  final arch = switch (abi) {
    Abi.androidArm => 'arm',
    Abi.androidArm64 ||
    Abi.windowsArm64 ||
    Abi.linuxArm64 ||
    Abi.macosArm64 => 'arm64',
    Abi.windowsX64 || Abi.linuxX64 || Abi.macosX64 || Abi.androidX64 => 'amd64',
    _ => throw UnsupportedError('Unsupported architecture'),
  };
  final (platform, format) = switch (abi) {
    Abi.androidArm || Abi.androidArm64 || Abi.androidX64 => ('android', 'apk'),
    Abi.windowsX64 || Abi.windowsArm64 => ('windows', 'exe'),
    Abi.linuxArm64 || Abi.linuxX64 => ('linux', 'any'),
    Abi.macosArm64 || Abi.macosX64 => ('macos', 'dmg'),
    _ => throw UnsupportedError('Unsupported platform'),
  };
  return (platform: platform, arch: arch, format: format);
}

class UpdateLine {
  final String name;
  final String format;
  final Uri url;
  final String? digest;
  final int? size;

  UpdateLine._(this.name, this.format, this.url, this.digest, this.size);

  factory UpdateLine.parse(Map<String, dynamic> data, UpdateTarget target) {
    final url = Uri.parse(data['downloadUrl'] as String);
    final format = data['format'] as String;
    final direct = data['downloadType'] == 'direct';
    final digest = direct ? (data['sha256'] as String?)?.toLowerCase() : null;
    final name = (data['name'] as String).trim();
    if (data['platform'] != target.platform ||
        data['arch'] != target.arch ||
        (target.format == 'any'
            ? !const ['AppImage', 'rpm', 'deb'].contains(format)
            : format != target.format) ||
        name.isEmpty ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        (!direct && data['downloadType'] != 'browser') ||
        (direct && !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest ?? ''))) {
      throw const FormatException('Invalid update line');
    }
    return UpdateLine._(name, format, url, digest, data['fileSize'] as int?);
  }
}

sealed class UpdateDownload {
  const UpdateDownload(this.tag);

  final String tag;
}

final class UpdateDownloading extends UpdateDownload {
  const UpdateDownloading(super.tag, {this.received = 0, this.total = 0});

  final int received;

  /// Zero until the server reports a length.
  final int total;
}

final class UpdateReady extends UpdateDownload {
  const UpdateReady(super.tag, this.path, {this.digest});

  final String? digest;

  final String path;
}

@visibleForTesting
String? Function() resolveSelfUpdateSuffix = () => selfUpdateAssetSuffix(
  Abi.current(),
  windowsInstalled:
      system.isWindows &&
      canInstallWindowsUpdate(
        release: kReleaseMode,
        safeMode: safeModeBuild,
        installed: isInstalledWindowsBuild,
      ),
);

String? get selfUpdateSuffix => resolveSelfUpdateSuffix();

// The names follow the release matrix in .github/workflows/build.yaml.
String? selfUpdateAssetSuffix(Abi abi, {required bool windowsInstalled}) {
  return switch (abi) {
    Abi.androidArm64 => 'android-arm64-v8a.apk',
    Abi.androidArm => 'android-armeabi-v7a.apk',
    Abi.androidX64 => 'android-x86_64.apk',
    Abi.windowsX64 when windowsInstalled => 'windows-amd64-setup.exe',
    Abi.windowsArm64 when windowsInstalled => 'windows-arm64-setup.exe',
    _ => null,
  };
}

String releaseAssetName(String tag, String suffix) {
  final version = tag.startsWith('v') ? tag.substring(1) : tag;
  return '$appName-$version-$suffix';
}

Future<String> fileSha256(String path) {
  return Isolate.run(() async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  });
}

// The installer that relaunched the app may still hold its file open.
Future<void> clearUpdateDownloads() async {
  try {
    await app?.clearDownloads();
    await safeDeletePath(await appPath.updateDirPath);
  } on PlatformException catch (error) {
    commonPrint.log(
      'Clearing system downloads failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  } on FileSystemException catch (error) {
    commonPrint.log(
      'Clearing update downloads failed: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
  }
}

// All Windows builds query EXE releases. Only a regular installed release
// can run the installer and exit on behalf of an update.
bool canInstallWindowsUpdate({
  required bool release,
  required bool safeMode,
  required bool installed,
}) => release && !safeMode && installed;

// Inno Setup writes unins000.exe beside the app; the portable zip has none.
bool get isInstalledWindowsBuild {
  return File(join(appPath.executableDirPath, 'unins000.exe')).existsSync();
}

// inno_setup.iss waits for `updatefrom` to exit, then relaunches the app.
String windowsUpdateArguments(int pid) {
  return '/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=$pid';
}
