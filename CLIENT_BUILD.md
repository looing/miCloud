# miCloud 四端客户端联调

客户端复用 Panel 的登录、套餐和订单接口，订阅内容通过 micloud-always 的 `/slin/user` 获取。三个地址均填服务根地址，可带端口或部署前缀。不要填写用户令牌、密码或私钥。

| 构建参数 | 用途 | 桌面调试默认值 | Android 模拟器调试默认值 |
| --- | --- | --- | --- |
| PANEL_BASE_URL | Panel API | http://localhost:8080 | http://10.0.2.2:8080 |
| MICLOUD_BASE_URL | 订阅 API | http://localhost:2002 | http://10.0.2.2:2002 |
| PANEL_WEB_URL | 网页钱包 | http://localhost:9527 | http://10.0.2.2:9527 |

真机需要使用设备可达的服务地址，推荐 HTTPS。调试版 Android 仅为模拟器宿主和回环地址开放明文 HTTP。正式包必须配置 HTTPS，缺少地址时不会自动连接本机。面板和订阅 API 必须匹配，micloud-always 的 panel.baseUrl 应指向同一套 Panel。切换测试环境前先退出账号。

## 构建

本地开发使用 `flutter pub get`，再使用 `flutter run --dart-define-from-file=env.json`。只做界面调试可加 `--dart-define=SAFE_MODE=true`。安全模式不适用于验证实际代理连接。正常运行会使用系统代理、VPN 或桌面 Helper，应使用独立测试设备。

正式打包在对应宿主机设置上表三个环境变量，再运行相应命令。`setup.dart` 会生成 env.json，直接修改该文件不会保留到打包步骤。单独执行 flutter build 时请显式传递三个 `--dart-define` 参数或使用 `--dart-define-from-file`。

| 目标 | 命令 | 宿主依赖 |
| --- | --- | --- |
| Windows | `dart setup.dart windows --env stable` | Windows、Visual Studio C++、Rust、Go、Inno Setup |
| Linux | `dart setup.dart linux --env stable` | Linux、GTK、AppIndicator、libsecret、Rust、Go |
| macOS | `dart setup.dart macos --env stable` | macOS、Xcode、CocoaPods、Rust、Go、appdmg |
| Android | `dart setup.dart android --env stable` | Android SDK、NDK r28c、JDK 21、Go、签名配置 |

`.github/workflows/client-debug.yaml` 可在有完整源码和子模块的仓库手动运行。它在四个目标环境生成调试产物，不创建发布。地址从同名 GitHub Actions variables 传入，缺省使用上表的调试地址。原有正式打包流程也使用相同变量。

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
