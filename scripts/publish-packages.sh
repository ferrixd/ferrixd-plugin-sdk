#!/usr/bin/env bash
# Publish the packages to a registry: the Rust crates to crates.io, or the
# AssemblyScript SDK to npm. Versions the registry already has are skipped,
# so a failed release run can be repeated.
#
#   scripts/publish-packages.sh crates|npm [--dry-run]
#
# crates: cargo's credentials (CARGO_REGISTRY_TOKEN).
# npm:    NPM_TOKEN, else npm's own (trusted publishing, or `npm login`).
set -euo pipefail
cd "$(dirname "$0")/.."
kind=${1:-}
dry=${2:-}
case "$dry" in "" | --dry-run) ;; *) echo "unknown option $dry" >&2; exit 2 ;; esac

version=$(sed -n 's/^version = "\([^"]*\)".*/\1/p' Cargo.toml | head -n1)

# Every package carries its own copy of the licenses.
for dir in rust tools/mockhost assemblyscript go; do
  cmp LICENSE-MIT "$dir/LICENSE-MIT"
  cmp LICENSE-APACHE "$dir/LICENSE-APACHE"
done

# Whether the registry has the version at $1: 200 yes, 404 no, else unknown.
published() {
  local code
  code=$(curl -sSL --retry 3 -o /dev/null -w '%{http_code}' -A ferrixd-plugin-sdk-release "$1")
  case "$code" in
    200) return 0 ;;
    404) return 1 ;;
    *) echo "$1 answered $code" >&2; exit 1 ;;
  esac
}

case "$kind" in
  crates)
    for crate in ferrixd-plugin ferrix-mockhost; do
      if [ -n "$dry" ]; then
        cargo publish --dry-run --locked -p "$crate"
      elif published "https://static.crates.io/crates/$crate/$version/download"; then
        echo "$crate $version is already on crates.io"
      else
        cargo publish --locked -p "$crate"
      fi
    done
    ;;
  npm)
    if [ -n "$dry" ]; then
      npm pack --dry-run ./assemblyscript
    elif published "https://registry.npmjs.org/ferrixd-plugin/$version"; then
      echo "ferrixd-plugin $version is already on npm"
    else
      if [ -n "${NPM_TOKEN:-}" ]; then
        npmrc=$(mktemp)
        trap 'rm -f "$npmrc"' EXIT
        # npm expands the variable itself: the token is never written down.
        # shellcheck disable=SC2016
        echo '//registry.npmjs.org/:_authToken=${NPM_TOKEN}' > "$npmrc"
        export NPM_CONFIG_USERCONFIG=$npmrc
      fi
      npm publish ./assemblyscript --access public
    fi
    ;;
  *) echo "usage: $0 crates|npm [--dry-run]" >&2; exit 2 ;;
esac
