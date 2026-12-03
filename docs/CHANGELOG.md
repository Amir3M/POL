# Changelog

## 1.0.8

- Integrated upstream v1.0.22, including the fix for the connection crash on Android 10 and earlier.
- Improved WARP startup and recovery, DNS handling during sign-in, and UDP connections.
- Added a reset for connection settings that keeps accounts and the selected location. The desktop mode switch stays accessible in narrow windows.
- Bundled the Visual C++ runtime with the Windows downloads. The Windows and Linux desktop apps now run under their AMiR names.

## 1.0.7

- Added Cloudflare WARP on Android, Windows and Linux. Automatic mode tries the direct Mozilla connection first, then WARP if needed. WARP-only mode uses Cloudflare as the exit.
- Added WARP gateway diagnostics, a connection test, and WARP routing rules. A network change triggers a fresh path selection in Automatic mode.
- Both the Linux Debian package and portable archive include the WARP helper. Corresponding source and dependency notices are available with the release.

## 1.0.6

- Windows now displays **AMiR VPN** as the network name for TUN connections, including after upgrading from 1.0.5. Disconnect and reconnect to create the branded adapter.
- Windows uses a dedicated AMiR VPN tunnel service. If prompted on first use after upgrading, choose **Install** and approve the Windows administrator prompt.

## 1.0.5

- Updated the About screen, backup filenames, desktop labels, and documentation to use AMiR VPN branding.

## 1.0.4

- Removed the Share Proxy quick mode and its dedicated sharing service from Android.
- Updated the Windows and Linux tray icons to show the AMiR VPN logo in every connection state.
- Added automatic updates from stable releases in `Amir3M/POL`. Desktop archives use signed release checksums. Android checks the package identity and signing certificate before handing the update to the system installer.
- Users of 1.0.3 and earlier can install 1.0.4 once using the existing update screen or the release downloads.

## 1.0.3

- Updated the connection core to v1.0.20 on Android, Windows, and Linux. It refreshes transport selection when the network changes and improves retry behavior and location latency tests.
- Integrated the core's local data usage counters and API. The AMiR app continues to show its existing account quota view.
- Retained the Android regional routing lists, Share Proxy, and the AMiR VPN release source for app updates.

## 1.0.2 — Android

- Added Share Proxy as a fourth option in the Android quick mode panel, with a first-use confirmation and protected SOCKS5 access.
- Added endpoint selection, network status, connection details, credential rotation, QR codes, and Android sharing.
- New Android installations show the quick mode panel by default. Existing installations keep their selection.
- The Android updater looks for the newest stable release containing an Android package. Desktop packages remain on the existing stable release.

## 1.0.1

- Corrected Linux window rendering and added a Debian/Ubuntu package.
