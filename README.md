# miCloud

miCloud 是基于 [FlClash](https://github.com/chen08209/FlClash) 开发的客户端，支持 Android、Windows、Linux 和 macOS。登录后可同步订阅、购买套餐、查看订单和管理账户。

[下载正式版](https://github.com/looing/miCloud/releases/latest) · [构建与联调](CLIENT_BUILD.md) · [发布指南](RELEASE.md)

## 开发

```sh
git clone --recurse-submodules https://github.com/looing/miCloud.git
cd miCloud
git -C plugins/prism_ui apply ../../tool/prism-hover.patch
flutter pub get
```

首次检出后应用一次界面补丁。项目保留内部 Dart 包名和原有内核通信协议。调试包默认使用本地服务，正式版必须设置三个 HTTPS 地址。

## 许可与致谢

本项目使用 [GPL-3.0](LICENSE)。感谢 FlClash、mihomo 和所有上游贡献者。上游说明见[中文版](docs-upstream-README_zh_CN.md)和[英文版](docs-upstream-README.md)，其中的下载链接仅适用于上游项目。
