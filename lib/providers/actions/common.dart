part of '../action.dart';

@Riverpod(keepAlive: true)
class CommonAction extends _$CommonAction {
  CoreController get _core => ref.read(coreHandlerProvider);
  bool _isUpdatingTraffic = false;
  CancelToken? _updateCancelToken;

  @override
  void build() {}

  void toggleRunning() {
    final running = !ref.read(isStartProvider);
    unawaited(
      globalState.safeRun(
        () => ref
            .read(setupActionProvider.notifier)
            .setRunning(
              running,
              initialize: running && !ref.read(initProvider),
            ),
      ),
    );
  }

  void updateSpeedStatistics() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(showTrayTitle: !state.showTrayTitle));
  }

  void updateMonochromeTrayIcon() {
    ref
        .read(appSettingProvider.notifier)
        .update(
          (state) =>
              state.copyWith(monochromeTrayIcon: !state.monochromeTrayIcon),
        );
  }

  void updateMode() {
    ref.read(patchClashConfigProvider.notifier).update((state) {
      final index = Mode.values.indexWhere((item) => item == state.mode);
      if (index == -1) return state;
      final nextIndex = index + 1 > Mode.values.length - 1 ? 0 : index + 1;
      return state.copyWith(mode: Mode.values[nextIndex]);
    });
  }

  Future<void> updateTraffic() async {
    if (_isUpdatingTraffic) {
      return;
    }
    _isUpdatingTraffic = true;
    try {
      final onlyStatisticsProxy = ref.read(
        appSettingProvider.select((state) => state.onlyStatisticsProxy),
      );
      final [traffic, totalTraffic] = await Future.wait([
        _readTraffic(() => _core.getTraffic(onlyStatisticsProxy)),
        _readTraffic(() => _core.getTotalTraffic(onlyStatisticsProxy)),
      ]);
      if (traffic != null) {
        ref.read(trafficsProvider.notifier).addTraffic(traffic);
      }
      if (totalTraffic != null) {
        ref.read(totalTrafficProvider.notifier).value = totalTraffic;
      }
    } finally {
      _isUpdatingTraffic = false;
    }
  }

  Future<Traffic?> _readTraffic(Future<Traffic> Function() request) async {
    try {
      return await request();
    } catch (error) {
      commonPrint.log(
        'updateTraffic error: $error',
        logLevel: coreFailureLogLevel(error),
      );
      return null;
    }
  }

  Future<bool> autoCheckUpdate({
    Future<Map<String, dynamic>?> Function()? check,
  }) async {
    final notify = ref.read(appSettingProvider).autoCheckUpdate;
    final Map<String, dynamic>? res;
    try {
      res = await (check ?? request.checkForUpdate)();
    } catch (error) {
      commonPrint.log(
        'checkForUpdate failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
    if (!notify && res?['forceUpdate'] != true) return false;
    await checkUpdateResultHandle(data: res);
    return res != null;
  }

  TextSpan _releaseSpan(BuildContext context, String tagName, String? body) {
    if (body != null && !body.contains('<!-- flclash:changelog:')) {
      return TextSpan(
        text: '$tagName\n\n$body',
        style: AppTextStyle.body.of(context),
      );
    }
    final version = parseReleaseChangelog(body);
    return TextSpan(
      text: '$tagName \n',
      style: AppTextStyle.title2.of(context),
      children: version == null
          ? [
              TextSpan(text: '\n', style: AppTextStyle.subheadline.of(context)),
              for (final submit in parseReleaseBody(body))
                TextSpan(
                  text: '- $submit \n',
                  style: AppTextStyle.subheadline.of(context),
                ),
            ]
          : _changelogSpans(context, version),
    );
  }

  List<TextSpan> _changelogSpans(
    BuildContext context,
    ChangelogVersion version,
  ) {
    return [
      for (final group in version.visibleGroups) ...[
        TextSpan(
          text:
              '\n${changelogGroupTitle(currentAppLocalizations, group.type)}\n',
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(
                color: group.type == ChangelogType.breaking
                    ? context.colorScheme.error
                    : context.colorScheme.primary,
              ),
        ),
        for (final entry in group.entries)
          TextSpan(
            text: '• ${entry.text}\n',
            style: AppTextStyle.subheadline.of(context),
          ),
      ],
    ];
  }

  bool _showingUpdate = false;
  Map<String, dynamic>? _pendingRelease;

  Future<void> checkUpdateResultHandle({
    Map<String, dynamic>? data,
    bool isUser = false,
  }) async {
    if (data == null) {
      if (isUser) {
        await dialogs.showAlert(
          title: currentAppLocalizations.checkUpdate,
          message: TextSpan(text: currentAppLocalizations.checkUpdateError),
        );
      }
      return;
    }
    if (_showingUpdate || ref.read(updateDownloadStateProvider) != null) return;
    final lines = data['lines'] as List<UpdateLine>;
    if (lines.isEmpty) return;
    final tag = data['tag_name'] as String;
    final requiredUpdate = data['forceUpdate'] == true;
    final l = currentAppLocalizations;
    var index = 0;
    _showingUpdate = true;
    _pendingRelease = data;
    try {
      var working = false;
      var exiting = false;
      var verified = false;
      for (;;) {
        final accepted = await dialogs.showCommonDialog<bool>(
          dismissible: !requiredUpdate,
          child: StatefulBuilder(
            builder: (context, setState) {
              final line = lines[index];
              return PopScope(
                canPop: !requiredUpdate,
                child: AlertDialog(
                  title: requiredUpdate ? '需要更新才能继续' : l.discoverNewVersion,
                  actions: [
                    TextButton(
                      onPressed: () {
                        if (working) {
                          exiting = true;
                          cancelUpdateDownload();
                        }
                        Navigator.of(context).pop(false);
                      },
                      child: Text(
                        requiredUpdate
                            ? l.exit
                            : isUser
                            ? l.cancel
                            : l.noLongerRemind,
                      ),
                    ),
                    TextButton(
                      onPressed: working || verified
                          ? null
                          : () async {
                              if (!requiredUpdate || line.digest == null) {
                                Navigator.of(context).pop(true);
                                return;
                              }
                              setState(() => working = true);
                              try {
                                await _downloadUpdate(
                                  tag,
                                  _packageName(tag, line),
                                  line,
                                  onVerified: () => verified = true,
                                );
                                if (exiting || !context.mounted) return;
                                if (ref.read(updateDownloadStateProvider)
                                    is UpdateReady) {
                                  await installUpdate();
                                }
                              } finally {
                                if (context.mounted) {
                                  setState(() => working = false);
                                }
                              }
                            },
                      child: working
                          ? Consumer(
                              builder: (context, ref, _) {
                                final state = ref.watch(
                                  updateDownloadStateProvider,
                                );
                                if (state is! UpdateDownloading) {
                                  return const Text('正在处理…');
                                }
                                if (state.total <= 0) {
                                  return Text(
                                    '下载中 · ${state.received.traffic.show}',
                                  );
                                }
                                if (state.received >= state.total) {
                                  return const Text('正在校验…');
                                }
                                return Text(
                                  '下载中 ${state.received * 100 ~/ state.total}%',
                                );
                              },
                            )
                          : Text(
                              verified
                                  ? '已验证'
                                  : line.digest == null
                                  ? l.goDownload
                                  : requiredUpdate
                                  ? '立即更新'
                                  : l.update,
                            ),
                    ),
                  ],
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SelectableText.rich(
                        _releaseSpan(context, tag, data['body'] as String?),
                      ),
                      const SizedBox(height: 12),
                      if (verified) const Text('安装包校验成功，测试模式不会执行安装。'),
                      if (lines.length == 1)
                        Text(
                          "${line.name} · ${line.format} · ${line.digest == null ? '浏览器' : '直链'}",
                        )
                      else
                        for (var i = 0; i < lines.length; i++)
                          TextButton(
                            onPressed: working
                                ? null
                                : () => setState(() {
                                    if (index != i) verified = false;
                                    index = i;
                                  }),
                            child: Text(
                              "${i == index ? '✓  ' : ''}${lines[i].name} · ${lines[i].format} · ${lines[i].digest == null ? '浏览器' : '直链'}",
                            ),
                          ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
        if (accepted != true) {
          if (requiredUpdate) {
            await ref.read(systemActionProvider.notifier).handleExit();
            continue;
          }
          if (!isUser && accepted == false) {
            ref
                .read(appSettingProvider.notifier)
                .update((state) => state.copyWith(autoCheckUpdate: false));
          }
          return;
        }
        final line = lines[index];
        if (line.digest == null) {
          try {
            if (!await launchUrl(
              line.url,
              mode: LaunchMode.externalApplication,
            )) {
              throw StateError('browser');
            }
            if (!requiredUpdate) return;
          } catch (_) {
            dialogs.showBanner('无法打开浏览器，请切换线路');
            index = (index + 1) % lines.length;
          }
          continue;
        }
        unawaited(_downloadUpdate(tag, _packageName(tag, line), line));
        return;
      }
    } finally {
      _showingUpdate = false;
    }
  }

  String _packageName(String tag, UpdateLine line) =>
      releaseAssetName(tag, selfUpdateSuffix ?? 'package.${line.format}');

  Future<void> testUpdateDownload() async {
    final release = await globalState.loadingRun(
      () async => (value: await request.latestRelease()),
      title: currentAppLocalizations.updateDownloadTest,
      tag: LoadingTag.checkUpdate,
    );
    if (release != null) {
      await checkUpdateResultHandle(data: release.value, isUser: true);
    }
  }

  Future<void> _downloadUpdate(
    String tag,
    String name,
    UpdateLine line, {
    VoidCallback? onVerified,
  }) async {
    final download = ref.read(updateDownloadStateProvider.notifier);
    if (download.value != null) return;
    final cancelToken = CancelToken();
    _updateCancelToken = cancelToken;
    download.value = UpdateDownloading(tag);
    if (onVerified == null) {
      dialogs.showBanner(currentAppLocalizations.updateDownloadStarted);
    }
    try {
      final directory = await appPath.updateDirPath;
      await clearUpdateDownloads();
      await Directory(directory).create(recursive: true);
      var shown = 0;
      final path = await request.downloadVerifiedRelease(
        line: line,
        name: name,
        directory: directory,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          // Every chunk would otherwise rebuild the status on its own frame.
          final step = total > 0 ? total / 100 : 1 << 20;
          if (received - shown < step && received != total) return;
          shown = received;
          download.value = UpdateDownloading(
            tag,
            received: received,
            total: total,
          );
        },
      );
      if (cancelToken.isCancelled) {
        download.value = null;
        await clearUpdateDownloads();
        return;
      }
      if (selfUpdateSuffix == null && line.format == 'exe') {
        await clearUpdateDownloads();
        download.value = null;
        if (onVerified != null) {
          onVerified();
        } else {
          dialogs.showBanner('安装包校验成功，测试模式不会执行安装。', level: BannerLevel.success);
        }
        return;
      }
      if (selfUpdateSuffix == null) {
        final saved = await picker.saveFile(
          name,
          await File(path).readAsBytes(),
        );
        download.value = null;
        await clearUpdateDownloads();
        if (saved != null) {
          dialogs.showBanner('已保存 $name', level: BannerLevel.success);
        }
        return;
      }
      download.value = UpdateReady(tag, path, digest: line.digest);
      if (_pendingRelease?['forceUpdate'] == true) return;
      dialogs.showBanner(
        currentAppLocalizations.updateReadyTip,
        level: BannerLevel.success,
        onTap: () => unawaited(installUpdate()),
      );
    } catch (error) {
      download.value = null;
      await clearUpdateDownloads();
      if (error is DioException && CancelToken.isCancel(error)) {
        return;
      }
      commonPrint.log(
        'Update download failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
      await _showUpdateFailure(
        userFacingErrorMessage(error, currentAppLocalizations),
      );
    } finally {
      if (identical(_updateCancelToken, cancelToken)) {
        _updateCancelToken = null;
      }
    }
  }

  void cancelUpdateDownload() {
    _updateCancelToken?.cancel();
  }

  Future<void> discardUpdate() async {
    if (ref.read(updateDownloadStateProvider) is! UpdateReady) return;
    ref.read(updateDownloadStateProvider.notifier).value = null;
    await clearUpdateDownloads();
  }

  Future<void> installUpdate() async {
    final download = ref.read(updateDownloadStateProvider);
    if (download is! UpdateReady ||
        (system.isWindows && selfUpdateSuffix == null)) {
      return;
    }
    if (download.digest != null &&
        (!await File(download.path).exists() ||
            await fileSha256(download.path) != download.digest)) {
      await discardUpdate();
      await _showUpdateFailure(currentAppLocalizations.updateInstallFailed);
      return;
    }
    if (system.isAndroid) {
      ref.read(updateDownloadStateProvider.notifier).value = null;
      final status = await app?.installPackage(download.path);
      await clearUpdateDownloads();
      if (status != null && packageInstallFailed(status)) {
        await _showUpdateFailure(currentAppLocalizations.updateInstallFailed);
      }
      return;
    }
    final started = windows?.runas(download.path, windowsUpdateArguments(pid));
    if (started == true) {
      await ref.read(systemActionProvider.notifier).handleExit();
    } else if (started == false) {
      await discardUpdate();
      await _showUpdateFailure(currentAppLocalizations.updateInstallFailed);
    }
  }

  Future<void> _showUpdateFailure(String message) async {
    final res = await dialogs.showMessage(
      title: currentAppLocalizations.updateFailed,
      message: TextSpan(text: message),
      confirmText: currentAppLocalizations.goDownload,
    );
    if (res == true && !_showingUpdate && _pendingRelease != null) {
      await discardUpdate();
      await checkUpdateResultHandle(data: _pendingRelease, isUser: true);
    }
  }
}
