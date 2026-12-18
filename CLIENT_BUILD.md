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

## Windows IDEA 远程验证 Intel Mac

使用个人可信的 Mac 和专用 macOS 测试用户。构建在临时目录运行，不替换 /Applications 里的软件。Release 和 DMG 与正式客户端使用同一个应用标识，可能共用用户数据、钥匙串和代理设置。测试前退出已有的 miCloud，使用测试账号。

### 一次性配置

1. Mac 的「系统设置 → 通用 → 共享」开启「远程登录」，只允许测试用户。保持该用户登录桌面并解锁钥匙串。需要看界面时使用已有远程桌面或开启屏幕共享。建议通过局域网或 VPN 连接。无需给 SSH 开放完全磁盘访问权限。
2. 在 Mac 安装完整 Xcode 并首次打开完成初始化。Intel 机型选择 [Xcode 26.6 Universal](https://developer.apple.com/download/all/?q=Xcode%2026.6)，建议放在 /Applications/Xcode.app。脚本也支持 ~/Applications/Xcode.app 和 ~/Downloads/Xcode.app，在下载目录会先验证 Apple 签名。准备与 CI 对齐的 Flutter 3.50.0、Go 1.27.1、rustup 和 plugins/rust_api/rust/rust-toolchain.toml 指定的 Rust、CocoaPods 和 Git。优先查找 ~/.local/share/micloud-dev/flutter 中的专用 Flutter SDK，也支持 ~/develop/flutter 或 ~/development/flutter，Go 使用 /usr/local/go，Rust 使用 ~/.cargo。脚本也搜索 /usr/local/bin 和 /opt/homebrew/bin。制作 DMG 另需 Node.js、npm 和 appdmg，提前运行 npm install -g appdmg。Mac 需要能访问 GitHub、curl.se 和依赖源。
3. Windows 安装 OpenSSH 客户端、Python 3.10+ 和 Git，在 IDEA 启用 Shell Script 插件。PowerShell 如已有专用密钥可直接复用，避免覆盖已有文件。新密钥可用以下命令生成。

```powershell
ssh-keygen -t ed25519 -f "$HOME\.ssh\micloud_mac"
Get-Content "$HOME\.ssh\micloud_mac.pub"
```

将输出的整行公钥追加到 Mac 测试用户的 ~/.ssh/authorized_keys。可在 Mac 终端执行以下命令，将占位内容替换成真正的公钥。私钥始终留在 Windows。

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
printf '%s\n' '这里粘贴整行公钥' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

4. Windows 的 %USERPROFILE%\.ssh\config 增加以下配置，替换地址、端口和用户名。确保文件名没有 .txt 后缀。

```sshconfig
Host micloud-mac
    HostName 192.168.1.50
    Port 22
    User macuser
    IdentityFile ~/.ssh/micloud_mac
    IdentitiesOnly yes
```

首次在 PowerShell 运行 ssh micloud-mac，核对显示的主机密钥类型和 Mac 上对应密钥的 SHA256 指纹后再确认，输入 exit 返回 Windows。若设置了密钥口令，先启用 Windows OpenSSH Authentication Agent 服务，再在普通用户 PowerShell 执行以下命令。

```powershell
ssh-add "$HOME\.ssh\micloud_mac"
ssh -o BatchMode=yes micloud-mac uname -m
```

最后一条应输出 x86_64。IDEA 不会交互式询问密码或自动接受未知主机。仅对可信设备配置此别名，构建会发送当前项目源码。

远程脚本仅在构建进程内配置 Flutter 中国镜像、goproxy.cn、npmmirror 和 rsproxy.cn。优先使用 ~/.local/share/micloud-dev 下的独立工具链，Cargo 依赖镜像由该目录中的 cargo/config.toml 配置。远程构建直连镜像和源码站点，忽略终端及 Git 的代理配置。Debug、Release 和 DMG 均启用 SAFE_MODE，适合验证签名、启动和界面，不用于代理连接测试。正式发布保持原配置。GitHub 源码、Apple 组件和校验固定的 CA 文件保留原始来源。

### 在 IDEA 运行

IDEA 运行配置仅保留在本地。也可以在项目根目录执行 `python tool/remote_macos.py check`，将 `check` 换为 `release`、`debug` 或 `dmg` 即可运行对应任务。

- **miCloud macOS - 环境检查** 检查 SSH、桌面登录用户、架构、工具链和剩余空间，不上传项目。
- **miCloud macOS - Release** 优先用来复测启动闪退。使用 Release 签名配置，校验签名和架构，启动 12 秒后报告进程状态。日志在 IDEA 中持续显示，从 Mac 菜单栏彻底退出客户端结束运行。
- **miCloud macOS - Debug** 适合开发期间检查界面和请求。与 Release 一样直接运行编译后的应用，不附加 Dart 调试器，不支持热重载。
- **miCloud macOS - DMG** 使用 pre 环境和 Release 编译模式，挂载安装包、复制应用、验签、启动并自动退出。验证通过的 DMG 留在 Mac 的 ~/Downloads/miCloud-test-*.dmg。可在 Finder 中再次手动测试。该流程无法模拟浏览器下载的隔离标记或 Apple 公证。

本地只检查归档可运行 `python tool/remote_macos.py release --dry-run`。每次远程构建上传一份新的源码快照，包括已跟踪文件的未提交修改、两个子模块和常见新源码。新增的其他资源需先 git add。无需推送、打标签或创建 Release。正常退出会清理临时项目，保留用户级依赖缓存。如果 ~/.local/share/micloud-dev 中存在本次准备的 swift.tgz 和 libsqlite3.dylib，构建脚本会先校验 SHA-256，再在临时项目中复用 LaunchAtLogin 9a894d7 和 SQLite 3.9.1 的 Intel 动态库。

只读取 .micloud/dev.json 中三个服务根地址，不上传整个文件。留空可验证启动，Debug 的 localhost 指 Mac。联调时填写 Mac 可达的 PANEL_BASE_URL、MICLOUD_BASE_URL、PANEL_WEB_URL，Release 和 DMG 仅使用 HTTPS 地址。不要在地址中包含令牌。若没有配置文件，可复制 tool/dev.example.json 到 .micloud/dev.json。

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
