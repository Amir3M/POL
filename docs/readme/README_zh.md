# AMiR VPN

Based on Firefox IP Protection by Mozilla.

[English](../../README.md) · [فارسی](README_fa.md) · [Русский](README_ru.md) · [简体中文](README_zh.md)

| 平台 | 最新稳定版下载 |
| --- | --- |
| Android 7 或更高版本 | [已签名 APK](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-android.apk) |
| Windows x64 | [安装程序](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-setup-x64.exe) · [便携 ZIP](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-x64.zip) |
| Linux x64 | [Debian / Ubuntu 软件包](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.deb) · [便携压缩包](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.tar.gz) |

在 Android、Windows 和 Linux 上，可在 **Settings → WARP → WARP mode** 选择连接方式。**Automatic** 会先直连 Mozilla，如果失败，再尝试通过 WARP 连接。选择 **WARP only** 并确认后，流量将直接从 Cloudflare 网络出口访问互联网。 你也可以在路由设置中选择哪些目标使用 WARP。

使用自己的 Mozilla 账户登录。应用会显示该账户的可用流量。从 1.0.4 版起，应用会从此仓库下载稳定更新并打开安装程序。系统可能会要求确认安装或输入管理员密码。要手动检查更新，请打开 **About → Check for updates**。

[稳定版、源代码和校验和](https://github.com/Amir3M/POL/releases/latest) · [GNU GPL v3](../../LICENSE)
