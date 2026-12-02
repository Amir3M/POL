# AMiR VPN

Based on Firefox IP Protection by Mozilla.

[English](README.md) · [فارسی](docs/readme/README_fa.md) · [Русский](docs/readme/README_ru.md) · [简体中文](docs/readme/README_zh.md)

| Platform | Latest stable downloads |
| --- | --- |
| Android 7 or later | [Signed APK](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-android.apk) |
| Windows x64 | [Installer](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-setup-x64.exe) · [Portable ZIP](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-x64.zip) |
| Linux x64 | [Debian / Ubuntu package](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.deb) · [Portable archive](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.tar.gz) |

Cloudflare WARP is available on Android, Windows, and Linux. In **Settings → WARP → WARP mode**, **Automatic** tries Mozilla directly first and can reach it through WARP if that route fails. **WARP only** uses Cloudflare as the exit and asks for confirmation. You can also choose which destinations use WARP under routing settings.

Sign in with your Mozilla account. The app shows the quota reported for that account.

AMiR VPN checks this repository for stable updates. Version 1.0.4 and later download updates and open the installer. Android may request installation permission. Debian or Ubuntu may request an administrator password. You can also check manually in **About → Check for updates**.

On Debian or Ubuntu, install the downloaded package with `sudo apt install ./amir-vpn-linux-x64.deb`. Launch **AMiR VPN** from the app menu.

For the portable builds, extract the archive and open `AMiR VPN.exe` on Windows or run `./amir-vpn` on Linux from the extracted folder.

[Latest release, source and checksums](https://github.com/Amir3M/POL/releases/latest) · [GNU GPL v3](LICENSE)
