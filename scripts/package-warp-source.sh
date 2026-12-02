#!/usr/bin/env bash
# Assemble the source corresponding to the separately distributed WARP executable.
# Run on a Linux build host with Git, Cargo, gzip and GNU tar.
set -euo pipefail

output="$(realpath -m "${1:?Usage: package-warp-source.sh OUTPUT.tar.gz}")"
project="$(cd "$(dirname "$0")/.." && pwd)"
repo=https://github.com/arman-org/Aether.git
tag=arman-v2.4.0-1
commit=f129cc45ae1a190ea3546d4a571a3db4a52babfe
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
source_dir="$work/aether-source"

git init -q "$work/checkout"
git -C "$work/checkout" fetch -q --no-tags --depth=1 "$repo" "refs/tags/$tag"
test "$(git -C "$work/checkout" rev-parse 'FETCH_HEAD^{commit}')" = "$commit"
# An archive contains gitlinks, not submodule contents. A future pin with
# gitlinks needs to include those sources before it can be distributed.
if git -C "$work/checkout" ls-tree -r "$commit" | awk '$1 == "160000" {found=1} END {exit !found}'; then
  echo "The pinned engine contains submodules. Include their exact source." >&2
  exit 1
fi
mkdir "$source_dir"
git -C "$work/checkout" archive "$commit" | tar -xf - -C "$source_dir"
install -m 0644 "$project/docs/licenses/AETHER.md" "$source_dir/AMiR-DISTRIBUTION.md"
(
  cd "$source_dir/aether"
  # Preserve the upstream Cargo configuration and add a local mirror of
  # all locked Rust dependencies, including their license files.
  cargo vendor --locked --versioned-dirs vendor > "$work/vendor.toml"
  printf '\n' >> .cargo/config.toml
  cat "$work/vendor.toml" >> .cargo/config.toml
  CARGO_HOME="$work/empty-cargo-home" cargo metadata --offline --locked --format-version 1 > /dev/null
)
mkdir -p "$(dirname "$output")"
tar -C "$work" --sort=name --owner=0 --group=0 --numeric-owner --mtime='@0' \
  -czf "$output" aether-source
