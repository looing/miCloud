# miCloud 四端客户端联调

客户端复用 Panel 的登录、套餐和订单接口，订阅内容通过 miCloud Gateway 的 `/slin/user` 获取。三个地址均填服务根地址，可带端口或部署前缀。不要填写用户令牌、密码或私钥。

| 构建参数 | 用途 | 桌面调试默认值 | Android 模拟器调试默认值 |
| --- | --- | --- | --- |
| PANEL_BASE_URL | Panel API | http://localhost:8080 | http://10.0.2.2:8080 |
| MICLOUD_BASE_URL | 订阅 API | http://localhost:2002 | http://10.0.2.2:2002 |
| PANEL_WEB_URL | 网页钱包 | http://localhost:9527 | http://10.0.2.2:9527 |

真机需要使用设备可达的服务地址，推荐 HTTPS。调试版 Android 仅为模拟器宿主和回环地址开放明文 HTTP。正式包必须配置 HTTPS，缺少地址时不会自动连接本机。面板和订阅 API 必须匹配，miCloud Gateway 的 panel.baseUrl 应指向同一套 Panel。切换测试环境前先退出账号。

## Windows 上用 IntelliJ IDEA 一键打包

在 IDEA 中打开包含 `pubspec.yaml` 的项目根目录，启用内置 Shell Script 插件。在运行配置下拉框选择 `miCloud 开发包` 开头的目标，点击运行。无需连接设备。支持 Android 手机 ARM64、Android 模拟器 x64、Windows x64 和 Linux x64（WSL）。结果保存在 `dist/dev`，每个包都有独立的 `.sha256` 文件。Windows 需要解压整个 ZIP 后运行 miCloud.exe。

第一次运行会从 `tool/dev.example.json` 创建本机 `.micloud/dev.json`。这里的配置和工具缓存不随 Git 提交，执行 flutter clean 也会保留。修改后直接再次运行即可。

- `version` 可填 `0.0.1`，留空使用 pubspec 的三段版本号。开发包默认检查 Panel 的 beta 渠道。
- 三个服务地址留空时，模拟器使用 `10.0.2.2`，Windows 使用 localhost，手机使用 `127.0.0.1`。手机可改填可达的三个局域网或 HTTPS 地址，也可通过 USB 调试连接电脑后执行 `adb reverse tcp:8080 tcp:8080`、`adb reverse tcp:2002 tcp:2002` 和 `adb reverse tcp:9527 tcp:9527`。仅在受信的本机测试环境使用 HTTP。
- `flutterSdk`、`androidSdk`、`javaHome` 可覆盖当前环境的 SDK 路径。路径建议用正斜杠。Android 需要 JDK 21、NDK r28c 和 libclang，脚本优先读取 `.micloud/llvm/libclang.dll`，也支持 LIBCLANG_PATH。Windows 需安装 VS C++ ATL。已配置的机器可使用 `.micloud/atl/Contents/VC/Tools/MSVC/<版本>/atlmfc` 下的本地 ATL 文件。
- 脚本在本次进程使用国内 Flutter、Pub、Go、Rust 和 Gradle 镜像。依赖优先复用缓存。不要同时启动两个目标。
- 命令行等价用法为 `powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tool/build-dev.ps1 -Target arm64`，其他可选目标为 `x64`、`windows` 和 `linux`。

### Linux 开发包

选择 `miCloud 开发包 - Linux x64 (WSL)`。运行配置使用 WSL2 的 `Ubuntu-24.04`，以该发行版的 root 用户构建，仅用于可信源码。需先初始化 Git 子模块，并在 Linux 配置 Flutter（`/opt/micloud-build/flutter`）、Go（`/opt/micloud-build/sdk-go` 或系统路径）、Rust、Clang、CMake、Ninja、rsync、GTK、AppIndicator 和 libsecret 开发库。脚本将当前源码同步到专用缓存 `/opt/micloud-build/idea`，下次会清理其中已移除的源码，请勿在该目录存放个人文件。

WSL 使用 NAT 时，空白地址在打包时自动填入 Windows 网关 IP，端口依次为 8080、2002、9527。Windows 服务需要监听可达的地址，并允许来自 WSL 的访问。网关变化后请重新打包。其他 Linux 电脑请在 `.micloud/dev.json` 显式填写可达地址再打包。

将 `dist/dev` 中的压缩包和同名校验文件放到 Linux 的同一目录，在具有桌面会话和已解锁密钥环的普通用户下执行以下命令，按实际版本替换文件名。

```bash
sha256sum -c miCloud-0.0.1-linux-x64-debug.tar.gz.sha256
mkdir -p micloud-dev
tar xzf miCloud-0.0.1-linux-x64-debug.tar.gz -C micloud-dev
./micloud-dev/miCloud
```

压缩包包含 Core 和 Helper。TUN 还需要 `/dev/net/tun` 和有权限的 Helper。WSL 的代理和路由仅作用于 Linux 环境。

## 构建

本地开发使用 `flutter pub get`，再使用 `flutter run --dart-define-from-file=env.json`。只做界面调试可加 `--dart-define=SAFE_MODE=true`。安全模式不适用于验证实际代理连接。正常运行会使用系统代理、VPN 或桌面 Helper，应使用独立测试设备。

正式打包在对应宿主机设置上表三个环境变量，再运行相应命令。`setup.dart` 会生成 env.json，直接修改该文件不会保留到打包步骤。单独执行 flutter build 时请显式传递三个 `--dart-define` 参数或使用 `--dart-define-from-file`。

| 目标 | 命令 | 宿主依赖 |
| --- | --- | --- |
| Windows | `dart setup.dart windows --env stable` | Windows、Visual Studio C++、Rust、Go、Inno Setup |
| Linux | `dart setup.dart linux --env stable` | Linux、GTK、AppIndicator、libsecret、Rust、Go |
| macOS | `dart setup.dart macos --env stable` | macOS、Xcode、CocoaPods、Rust、Go、appdmg |
| Android | `dart setup.dart android --env stable` | Android SDK、NDK r28c、JDK 21、Go、签名配置 |

`.github/workflows/client-debug.yaml` 可在有完整源码和子模块的仓库手动运行。在 [Client debug builds](https://github.com/looing/miCloud/actions/workflows/client-debug.yaml) 点击 Run workflow，选择 main 和目标平台。`all` 构建四端，`macos` 单独执行账号、订阅、首页和更新测试，检查应用包标识及结构，再启动进程观察 12 秒。成功后在 Artifacts 下载 `client-macos`。流程不创建标签或发布，仍需在真实 Mac 验收钥匙串、系统代理、Helper 授权和 TUN。地址从同名 GitHub Actions variables 传入，缺省使用上表的调试地址。原有正式打包流程也使用相同变量。

## 验收

1. 使用测试账号登录，确认账号和套餐信息。手动同步位于「我的」，运行中每 30 分钟也会尝试同步。
2. 在商店选套餐和周期，核对金额再确认。余额不足会打开网页钱包，付款由现有面板处理。不要使用真实订单进行自动化测试。
3. 核对「我的 → 套餐订单」的状态、金额、时间及分页。改密成功后重新登录。
4. 选择节点并连接，验证 Android VPN 授权和桌面系统代理，核对退出时的断开及订阅清理。
5. 发布前应在真机验证首次安装、断网重连、切换账号、系统权限和升级。

## 登录令牌

访问令牌和刷新令牌通过 flutter_secure_storage 保存。首次升级会写入并回读校验，再清理 SharedPreferences 中的旧令牌。邮箱和 API 地址仍作为普通偏好保存。退出时删除凭据。安全存储不可用时不回退到明文。

Windows 需要 VS C++ ATL，运行时使用 DPAPI。Android 使用 Keystore 保护密钥。macOS 使用 Keychain。Linux 构建需要 libsecret-1-dev，运行时需要已解锁的 Secret Service，如 GNOME Keyring。无桌面会话的 WSL 不具备这一条件。

运行 `flutter test test/account/token_store_test.dart` 验证迁移、刷新、服务隔离和退出。在 Windows 上还会用临时目录实际测试 DPAPI。

## Windows 上调试 Android

使用完整 JDK 21（需含 `jlink.exe`）、SDK 37、NDK 28.2.13676358。Windows NDK 没有自带 `libclang.dll` 时，将 `LIBCLANG_PATH` 指向包含此 DLL 的 LLVM 目录。Rust 构建钩子会从 NDK 获取 Android 系统头文件。若 Pub 缓存与项目跨盘导致 Kotlin 缓存错误，可在本次构建设置 `-Pkotlin.incremental=false`。

模拟器选择 x86_64，使用 `flutter build apk --debug --target-platform android-x64`。调试版默认通过 `10.0.2.2` 访问 Windows 宿主机。WSL 2 使用 NAT 时 Linux 桌面客户端的 localhost 指向 Linux 本身，跨系统联调需要在构建时注入可达的服务地址。

桌面默认窗口为 1100 × 720，启动时根据工作区缩小。旧版默认 420 × 760 会自动迁移，手动调整过的尺寸会保留。首页可用宽度达到 720 时分为两栏。
