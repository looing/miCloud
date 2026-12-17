# miCloud 发布指南

## 首次配置

在 [Actions Variables](https://github.com/looing/miCloud/settings/variables/actions) 创建三个 Repository variables。填写完整 HTTPS 根地址，可带部署前缀。不要包含用户凭据、查询参数或具体接口名。地址会写入客户端，任何人都可以查看。

| 变量 | 用途 | 示例 |
| --- | --- | --- |
| `PANEL_BASE_URL` | 登录、账户、套餐、订单和更新 API | `https://panel.example.com` |
| `MICLOUD_BASE_URL` | miCloud Gateway 订阅 API，程序会拼接 `/slin/user` | `https://sub.example.com` |
| `PANEL_WEB_URL` | 用户端网页钱包 | `https://web.example.com` |

在 [Actions Secrets](https://github.com/looing/miCloud/settings/secrets/actions) 配置 Android 签名。`KEYSTORE` 是签名文件的 Base64，`KEY_ALIAS` 是密钥别名，`STORE_PASSWORD` 是密钥库密码，`KEY_PASSWORD` 是密钥密码。请妥善离线备份。不要把签名文件、Base64 或密码提交到 Git。已经发布的应用必须沿用原签名。

首次发布且没有密钥时，可以用 JDK 的 keytool 在仓库外创建。在 PowerShell 中运行以下命令，交互输入密码，然后将剪贴板内容粘贴到 `KEYSTORE`。示例的 `KEY_ALIAS` 为 `micloud`。粘贴后清空剪贴板。

```powershell
keytool -genkeypair -keystore "$HOME/miCloud-release.jks" -storetype JKS -alias micloud -keyalg RSA -keysize 3072 -validity 10000
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME/miCloud-release.jks")) | Set-Clipboard
```

## 发布正式版

确认 main 上已经提交并推送目标代码，再在对应提交打一个递增的稳定标签。示例为首次发布，下一版可以用 `v0.0.2`。

```sh
git switch main
git pull --ff-only origin main
git tag v0.0.1
git push origin v0.0.1
```

[miCloud Release](https://github.com/looing/miCloud/actions/workflows/build.yaml) 仅由推送 `v` 开头的标签触发。要求 `v主版本.次版本.修订号`，每段 0 到 999，不带前导零。CI 在临时工作区设置 pubspec 版本，构建号为 `主版本 × 1000000 + 次版本 × 1000 + 修订号 + 1`，无需手动修改源码版本。禁止覆盖已发布的标签。请按顺序发布，避免并行发布不同版本。

配置缺失会在打包前失败。仅缺少变量或密钥时，补齐后在该次 Actions 运行选择 Re-run all jobs。若代码有误，修复后推送新标签。四个平台构建通过后，CI 自动将安装包和 SHA256SUMS 发布到 [GitHub Releases](https://github.com/looing/miCloud/releases)。Actions 也会保留 `miCloud-v0.0.1` 归档。若网络中断导致出现同名草稿，先核对草稿与产物再处理，工作流不会覆盖已发布的版本。

推送 main 或运行 IDEA 开发包配置不会发布。客户端只查询 Panel，GitHub 发布后需在 Panel 配置版本和线路。可以直接使用公开 Release 附件地址，也可以上传至其他下载站。私有仓库的附件需要访问权限，不适合作为匿名更新直链。

## 正式发布包

从下一次标签发布起，CI 只构建下列 5 个安装包，另附 `SHA256SUMS`。`v0.0.1` 已发布的文件继续保留。IDEA 开发包和手动构建仍可选择其他架构或格式。

| 平台 | Panel 架构 | 格式 |
| --- | --- | --- |
| Android 手机 | arm64 | apk |
| Windows x64 | amd64 | exe |
| Linux x64 | amd64 | AppImage |
| macOS Intel | amd64 | dmg |
| macOS Apple Silicon | arm64 | dmg |

原 Windows 便携版用户需手动安装 EXE 后才能走安装版更新。其他未覆盖的架构需单独构建对应版本，不能用不同架构的安装包替代。

## Android 覆盖升级

Android 从三段版本号计算 versionCode。使用正式签名的 release 包 `io.github.looing.micloud` 沿用上面的 CI 公式。调试、profile 和未配置正式签名的 release 包使用 `io.github.looing.micloud.dev`，在基础编号上加 `2027010000`，以允许同签名的 0.0.1 开发包覆盖早期 0.9.5 开发包。开发包主版本上限为 72。Panel 负责匹配架构，同一版本的拆分 APK 与通用 APK 使用相同编号。

| 版本 | 正式包 | 开发包 |
| --- | ---: | ---: |
| 0.0.1 | 2 | 2027010002 |
| 0.0.2 | 3 | 2027010003 |
| 0.0.3 | 4 | 2027010004 |

测试升级时，两个包须使用同一包名和签名。将两次构建的 `--build-name` 分别设为 `0.0.1` 和 `0.0.2`，并在 Panel 填写实际的新版本号。仅修改 `--build-number` 不会改变 Android 的 versionCode。请用独立测试环境分发开发包。正式包与开发包可共存，首次转用正式包时需重新登录。

## 在 Panel 发布

1. 部署 Panel 后端和前端，确认 Flyway 已执行 V28。反向代理需要允许客户端匿名访问 `GET /client/version/check`。自定义白名单也要包含该路径。
2. 将安装包上传到自己管理的 HTTPS 下载站、对象存储或网盘。不要将 Actions 产物的临时下载链接填入面板。
3. 在「客户端管理」新增版本，选择正式版，填写 `0.0.1` 和更新说明，先存草稿。正式打包使用 stable，`dart setup.dart <platform> --env pre` 使用 beta。独立 flutter build 可通过 `--dart-define=UPDATE_CHANNEL=beta` 切到测试版。
4. 按上表填写各线路的平台、架构和格式。Linux 选择 AppImage，Windows 选择 exe。
5. 直链必须能直接下载文件，粘贴 SHA256SUMS 中相应文件的 64 位哈希，文件大小以字节为单位，可留空。同一个包的镜像使用相同哈希。网盘分享页、提取码页面和自建下载页选浏览器，在更新说明注明提取码。版本接口公开，请勿填写私密凭证。
6. 将首选线路排在前面。测试下载和安装后将状态改为已发布。下架会停止下发该条记录，客户端仍能发现其他比当前版本高的已发布版本，无法用下架回退已安装的版本。

## 用户升级

默认启动检查，也可以在「我的 → 关于 → 检查更新」手动检查。最低版本只影响低于该值的客户端。强制更新适用于所有匹配的旧版本，关闭普通提醒后仍会检查强制策略。检查失败时允许继续使用。每次发布时请确认新版本的最低版本要求。

直链下载完成后会校验 SHA256。Android 和 Windows 安装版可在客户端确认安装，其余平台保存文件后手动安装。浏览器线路由用户自行下载和安装，客户端无法校验浏览器下载的文件。macOS 和 Windows 代码签名及公证需另行配置。旧版 GitHub 更新客户端需要先手动安装一次支持 Panel 的版本。
