# WARP engine

AMiR VPN bundles Aether 2.4.0 as a separate executable. Aether is maintained by CluvexStudio and licensed under the GNU Affero General Public License, version 3 only. The engine is built for MASQUE with its default Cargo features. The Android build links the C++ runtime statically. Each target archive provides the engine's original license and dependency notices.

The release asset `amir-vpn-warp-source.tar.gz` contains the exact engine source tree, including its local quiche crates, Cargo lockfile, vendored Rust dependencies, license files and build workflow. It also includes this distribution note. The original source commit is `f129cc45ae1a190ea3546d4a571a3db4a52babfe`, tag `arman-v2.4.0-1`. The app build checks the SHA-256 of every engine archive before packaging it. [Engine source](https://github.com/arman-org/Aether/tree/f129cc45ae1a190ea3546d4a571a3db4a52babfe) · [Original project](https://github.com/CluvexStudio/Aether)

## Building the engine

Extract the source archive and enter `aether-source/aether`. Install Rust and the target's toolchain. Follow `.github/workflows/arman-build.yml` at the root of the source archive for the target triple, compiler/SDK configuration, build flags, and license generation. Windows uses the static MSVC runtime, Linux uses musl, and Android uses NDK r26d and API 24. With the described toolchain installed, Cargo can read crate sources from the local `vendor` directory. For example, on a prepared Windows x64 build host run `cargo build --offline --locked --release --target x86_64-pc-windows-msvc`.

Place the resulting executable at `third_party/aether/windows-x64/aether.exe`, `third_party/aether/linux-amd64/aether`, or `third_party/aether/android-<ABI>/aether` in the AMiR VPN checkout and build the app for that target. See the app release workflow for staging Android native libraries and the engine's target-specific notices.
