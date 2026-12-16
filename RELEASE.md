# miCloud 发布指南

## 首次配置

在 [Actions Variables](https://github.com/looing/miCloud/settings/variables/actions) 创建三个 Repository variables。填写完整 HTTPS 根地址，可带部署前缀。不要包含用户凭据、查询参数或具体接口名。地址会写入客户端，任何人都可以查看。

| 变量 | 用途 | 示例 |
| --- | --- | --- |
| `PANEL_BASE_URL` | 登录、账户、套餐、订单 API | `https://panel.example.com` |
| `MICLOUD_BASE_URL` | micloud-always 订阅 API，程序会拼接 `/slin/user` | `https://sub.example.com` |
| `PANEL_WEB_URL` | 用户端网页钱包 | `https://web.example.com` |

在 [Actions Secrets](https://github.com/looing/miCloud/settings/secrets/actions) 配置 Android 签名。`KEYSTORE` 是签名文件的 Base64，`KEY_ALIAS` 是密钥别名，`STORE_PASSWORD` 是密钥库密码，`KEY_PASSWORD` 是密钥密码。请妥善离线备份。不要把签名文件、Base64 或密码提交到 Git。已经发布的应用必须沿用原签名。

首次发布且没有密钥时，可以用 JDK 的 keytool 在仓库外创建。在 PowerShell 中运行以下命令，交互输入密码，然后将剪贴板内容粘贴到 `KEYSTORE`。示例的 `KEY_ALIAS` 为 `micloud`。粘贴后清空剪贴板。

```powershell
keytool -genkeypair -keystore "$HOME/miCloud-release.jks" -storetype JKS -alias micloud -keyalg RSA -keysize 3072 -validity 10000
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME/miCloud-release.jks")) | Set-Clipboard
```

## 发布正式版

确认 main 上已经提交并推送目标代码，再在对应提交打一个递增的稳定标签。示例为首次发布，下一版可以用 `v1.0.1`。

```sh
git switch main
git pull --ff-only origin main
git tag v1.0.0
git push origin v1.0.0
```

[miCloud Release](https://github.com/looing/miCloud/actions/workflows/build.yaml) 仅由推送 `v` 开头的标签触发。要求 `v主版本.次版本.修订号`，每段 0 到 999，不带前导零。CI 在临时工作区设置 pubspec 版本，构建号为 `主版本 × 1000000 + 次版本 × 1000 + 修订号 + 1`，无需手动修改源码版本。禁止覆盖已发布的标签。请按顺序发布，避免并行发布不同版本。

配置缺失会在打包前失败。仅缺少变量或密钥时，补齐后在该次 Actions 运行选择 Re-run all jobs。若代码有误，修复后推送新标签。全部平台成功、产物检查及 SHA256SUMS 校验完成才会公开 Release。发布任务中断后若已存在同名草稿，检查资产完整性后再处理草稿。

## 用户升级

客户端默认启动检查 [最新正式版](https://api.github.com/repos/looing/miCloud/releases/latest)，也可在「我的 → 关于 → 检查更新」手动检查。Android 和 Windows 安装版支持应用内下载、校验和确认安装。Windows 便携版、Linux 和 macOS 打开发布页手动安装。macOS 和 Windows 代码签名及公证需另行配置。

旧 FlClash 包不会自动切换到这个更新源，需要先安装一次 miCloud。修改服务地址后需推送新标签，已安装版本不会动态读取仓库变量。只需要调试时可手动运行 Client debug builds，不发布 Release。
