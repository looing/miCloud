import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (input.userDefines['build_assets'] == false) {
      stdout.writeln('Skipping the Rust build: user-define build_assets=false');
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'rust',
      extraCargoEnvironmentVariables: _bindgenEnvironment(input),
    ).run(input: input, output: output);
  });
}

// rquickjs runs bindgen on Android, which must load the NDK's libclang; Linux
// NDKs before r26 keep it under lib64, later ones and every macOS NDK under lib.
Map<String, String> _bindgenEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets ||
      input.config.code.targetOS != OS.android) {
    return const {};
  }
  final compiler = input.config.code.cCompiler?.compiler;
  if (compiler == null) {
    return const {};
  }
  final llvmRoot = File.fromUri(compiler).parent.parent;
  for (final name in const ['lib', 'lib64']) {
    final directory = Directory(
      '${llvmRoot.path}${Platform.pathSeparator}$name',
    );
    if (directory.existsSync() && directory.listSync().any(_isLibclang)) {
      return {'LIBCLANG_PATH': directory.path};
    }
  }
  // The Windows NDK can ship without libclang.dll. Respect the host
  // LLVM installation selected for bindgen in that case.
  if (Platform.isWindows) {
    final path = Platform.environment['LIBCLANG_PATH'];
    if (path != null && File('$path/libclang.dll').existsSync()) {
      final triple = switch (input.config.code.targetArchitecture) {
        Architecture.x64 => 'x86_64-linux-android',
        Architecture.arm64 => 'aarch64-linux-android',
        Architecture.arm => 'armv7-linux-androideabi',
        _ => throw UnsupportedError('Unsupported Android architecture'),
      };
      final headers = triple.replaceFirst('armv7-', 'arm-');
      final root = llvmRoot.path.replaceAll('\\', '/');
      final resource = Directory('$root/lib/clang')
          .listSync()
          .whereType<Directory>()
          .firstWhere(
            (dir) => File('${dir.path}/include/stdbool.h').existsSync(),
          );
      final builtin = resource.path.replaceAll('\\', '/');
      final suffix = triple.replaceAll('-', '_');
      return {
        'LIBCLANG_PATH': path,
        'BINDGEN_EXTRA_CLANG_ARGS_$suffix':
            '--sysroot="$root/sysroot" -I"$root/sysroot/usr/include/$headers" '
            '-resource-dir="$builtin"',
      };
    }
  }
  throw StateError(
    'No libclang under ${llvmRoot.path} (lib or lib64); on Windows set LIBCLANG_PATH to the directory containing libclang.dll. The NDK Flutter '
    'passed cannot run bindgen for rquickjs',
  );
}

bool _isLibclang(FileSystemEntity entity) {
  return entity.path.split(Platform.pathSeparator).last.startsWith('libclang.');
}
