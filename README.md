# AMiR VPN

AMiR VPN brings a new visual identity to the public source of [Arman VPN](https://github.com/armanlife/arman-vpn-client) and uses the public connection core from [Arman VPN v1.0.20](https://github.com/armanlife/arman-vpn-client/releases/tag/v1.0.20). The Android, Windows, and Linux apps share the rounded logo, AMiR VPN name, and the light-to-black gradient on the home screen.

| Platform | Latest stable downloads |
| --- | --- |
| Android 7 and above | [Signed APK](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-android.apk) |
| Windows x64 | [Installer](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-setup-x64.exe) or [portable ZIP](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-x64.zip) |
| Linux x64 | [Debian / Ubuntu package](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.deb) or [portable archive](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.tar.gz) |

Use **About → Check for updates** to find a newer stable AMiR VPN release in this repository and open the download for your platform. Install the package after download. To move from an earlier preview to v1, download the stable package from this table once. On Debian or Ubuntu, install the downloaded package with `sudo apt install ./amir-vpn-linux-x64.deb`, then open AMiR VPN from the app menu or run `amir-vpn`. For the portable download, extract the archive and run `./arman-vpn` from the `amir-vpn` directory.

The [latest release](https://github.com/Amir3M/POL/releases/latest) contains checksums, corresponding source, and dependency notices.

The connection and sign-in implementation is based on the public Arman VPN source through [6692c4f](https://github.com/armanlife/arman-vpn-client/commit/6692c4f5da016ebcf75e4fd7732991ee46cb1ca5). The public core uses its built-in connection profile. The Windows installer uses a separate application registration and folder. The optional desktop TUN service retains its upstream identity.

- [Arman VPN source and documentation](https://github.com/armanlife/arman-vpn-client/tree/v1.0.20)
- [GNU General Public License v3](LICENSE)
