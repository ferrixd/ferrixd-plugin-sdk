#!/usr/bin/env bash
# Pack each SDK (with the licenses and spec/abi.json) and the demo plugins built by
# scripts/test-all.sh into release archives under the given directory.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-dist}
mkdir -p "$OUT"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

pack() { # archive name, paths...
  local name=$1
  shift
  mkdir -p "$STAGE/$name"
  cp LICENSE-MIT LICENSE-APACHE "$STAGE/$name/"
  mkdir -p "$STAGE/$name/spec" && cp spec/abi.json "$STAGE/$name/spec/"
  for p in "$@"; do
    mkdir -p "$STAGE/$name/$(dirname "$p")"
    cp -R "$p" "$STAGE/$name/$p"
  done
  tar czf "$OUT/$name.tar.gz" -C "$STAGE" "$name"
}

pack ferrixd-plugin-sdk-c c examples/c examples/cpp
# The Rust SDK as the packaged crate (workspace metadata resolved), the same
# file `cargo publish` would upload; a .crate file is a gzipped tarball.
cargo package --quiet --allow-dirty --no-verify -p ferrixd-plugin
version=$(sed -n 's/^version = "\([^"]*\)".*/\1/p' Cargo.toml | head -n1)
cp "target/package/ferrixd-plugin-$version.crate" "$OUT/ferrixd-plugin-sdk-rust.crate"

pack ferrixd-plugin-sdk-zig zig examples/zig
pack ferrixd-plugin-sdk-go go examples/go
pack ferrixd-plugin-sdk-assemblyscript assemblyscript examples/assemblyscript/assembly \
  examples/assemblyscript/package.json examples/assemblyscript/asconfig.json
pack ferrixd-plugin-sdk-nim nim examples/nim
pack ferrixd-plugin-sdk-d d examples/d
pack ferrixd-plugin-sdk-odin odin examples/odin
pack ferrixd-plugin-sdk-c3 c3 examples/c3

missing=0
for lang in rust c cpp zig go assemblyscript nim d odin c3; do
  [ -f "build/demo_$lang.wasm" ] || { echo "missing build/demo_$lang.wasm (run scripts/test-all.sh first)" >&2; missing=1; }
done
[ $missing = 0 ] || exit 1
mkdir -p "$STAGE/demo-plugins"
cp LICENSE-MIT LICENSE-APACHE examples/README.md build/demo_*.wasm "$STAGE/demo-plugins/"
tar czf "$OUT/demo-plugins.tar.gz" -C "$STAGE" demo-plugins
ls -l "$OUT"
