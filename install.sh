#!/usr/bin/env bash
# Installation guide for the AMiR VPN release packages.
set -euo pipefail

case "${1:---help}" in
  desktop | --help | -h | help)
    cat <<'HELP'
AMiR VPN for Linux x64

Download the Debian package or portable archive and its checksums:
  https://github.com/Amir3M/POL/releases/latest

Compare the download with the matching entry in SHA256SUMS.txt.
For Debian and Ubuntu, install the downloaded package:
  sudo apt install ./amir-vpn-linux-x64.deb

For the portable build, extract amir-vpn-linux-x64.tar.gz and run
./arman-vpn inside the amir-vpn directory.
HELP
    ;;
  server)
    cat <<'HELP'
For a source-based Linux systemd installation, open core/doc/OPERATOR.md
in the corresponding source archive:
  https://github.com/Amir3M/POL/releases/latest
HELP
    ;;
  remove-desktop | remove-server)
    printf '%s\n' 'Use the uninstall procedure for your existing installation.' >&2
    exit 1
    ;;
  *)
    printf '%s\n' 'Usage: bash install.sh [desktop | server | --help]' >&2
    exit 2
    ;;
esac
