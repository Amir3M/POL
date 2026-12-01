#!/bin/sh
# Install an already downloaded AMiR VPN package after Polkit authorization.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[ "$#" -eq 3 ] || fail 'Expected a package path, version and SHA-256 digest.'
[ "$(id -u)" -eq 0 ] || fail 'Administrator authorization is required.'
uid="${PKEXEC_UID:-}"
case "$uid" in
  ''|0|*[!0-9]*) fail 'Launch this installer through Polkit from a user session.' ;;
esac
user="$(getent passwd "$uid" | cut -d: -f1)"
[ -n "$user" ] || fail 'Could not identify the user requesting this update.'

package="$1"
version="$2"
digest="$3"
name=amir-vpn-linux-x64.deb
case "$package" in
  /*/amir-vpn-linux-x64.deb) ;;
  *) fail 'Unexpected update file name.' ;;
esac
case "$version" in
  ''|*[!0-9.]*) fail 'Unexpected update version.' ;;
esac
printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' ||
  fail 'Unexpected update version.'
printf '%s\n' "$digest" | grep -Eq '^[0-9a-f]{64}$' ||
  fail 'Unexpected update digest.'

installed="$(dpkg-query -W -f='${db:Status-Status} ${Version} ${Architecture}' amir-vpn)" ||
  fail 'AMiR VPN is not installed through the Debian package.'
set -- $installed
[ "$#" -eq 3 ] && [ "$1" = installed ] && [ "$3" = amd64 ] ||
  fail 'The installed AMiR VPN package is not supported by this update.'
dpkg --compare-versions "$version" gt "$2" ||
  fail 'The update is not newer than the installed package.'

stage="$(mktemp -d /var/tmp/amir-vpn-update.XXXXXXXXXX)"
trap 'rm -rf -- "$stage"' EXIT
base='https://github.com/Amir3M/POL/releases/latest/download'
fetch_release_file() {
  file="$1"
  effective="$(curl -q --fail --silent --show-error --location \
    --proto '=https' --proto-redir '=https' --max-redirs 5 \
    --connect-timeout 10 --max-time 30 --max-filesize 65536 \
    --output "$stage/$file" --write-out '%{url_effective}' \
    "$base/$file")" || fail 'Could not verify the stable release at Amir3M/POL.'
  case "$effective" in
    https://release-assets.githubusercontent.com/github-production-release-asset/1470071874/*) ;;
    https://github.com/Amir3M/POL/releases/download/v"$version"/"$file") ;;
    *) fail 'Release verification received data outside the AMiR VPN repository.' ;;
  esac
}
fetch_release_file SHA256SUMS.txt
fetch_release_file SHA256SUMS.txt.sig
key=/usr/lib/amir-vpn/update-key.der
[ -r "$key" ] || fail 'This installation has no trusted update signing key.'
base64 -d "$stage/SHA256SUMS.txt.sig" > "$stage/signature" ||
  fail 'The release signature could not be decoded.'
openssl pkeyutl -verify -keyform DER -pubin -inkey "$key" -rawin \
  -in "$stage/SHA256SUMS.txt" -sigfile "$stage/signature" >/dev/null 2>&1 ||
  fail 'The release signature is invalid.'
grep -Fxq "# AMiR VPN version: $version" "$stage/SHA256SUMS.txt" ||
  fail 'The stable release changed. Check for updates again.'
expected="$(awk -v file="$name" '
  $2 == file && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ { print $1; count++ }
  END { if (count != 1) exit 1 }
' "$stage/SHA256SUMS.txt")" || fail 'No unique Debian package digest in the release.'
[ "$expected" = "$digest" ] || fail 'The package digest differs from the release.'

# Read the supplied file with the caller's permissions. The private root-owned
# copy is the same file that is hashed, inspected and handed to APT.
timeout 120 runuser -u "$user" -- head -c 268435457 -- "$package" > "$stage/$name" ||
  fail 'Could not read the downloaded Debian package.'
[ "$(wc -c < "$stage/$name")" -le 268435456 ] || fail 'The package is too large.'
(cd "$stage" && printf '%s  %s\n' "$expected" "$name" | sha256sum --status --check -) ||
  fail 'The downloaded Debian package failed SHA-256 verification.'
[ "$(dpkg-deb -f "$stage/$name" Package)" = amir-vpn ] &&
  [ "$(dpkg-deb -f "$stage/$name" Version)" = "$version" ] &&
  [ "$(dpkg-deb -f "$stage/$name" Architecture)" = amd64 ] ||
  fail 'The downloaded package does not match this AMiR VPN release.'

DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends install "$stage/$name"
installed_version="$(dpkg-query -W -f='${Version}' amir-vpn)"
[ "$installed_version" = "$version" ] || fail 'The update did not install the expected version.'
