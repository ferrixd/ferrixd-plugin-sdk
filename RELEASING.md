# Releasing

A release is a published GitHub Release with the tag `vX.Y.Z`. Publishing it
starts [`release.yml`](.github/workflows/release.yml), which:

1. refuses the release unless the tag, `[workspace.package] version` in
   `Cargo.toml`, `assemblyscript/package.json` and a `## [X.Y.Z]` section in
   `CHANGELOG.md` all agree;
2. installs every toolchain, builds all demo plugins and runs the
   conformance scenario (`STRICT=1 scripts/test-all.sh`);
3. builds `ferrix-mockhost` for x86_64/aarch64 Linux, Apple Silicon macOS
   and x86_64 Windows;
4. attaches the binaries, one archive per SDK (`scripts/package-sdks.sh`; the
   Rust SDK as its packaged `.crate`),
   `demo-plugins.tar.gz` and `SHA256SUMS` to the release;
5. tags the Go module as `go/vX.Y.Z` (it lives in `go/`, so
   `go get github.com/ferrixd/ferrixd-plugin-sdk/go@vX.Y.Z` needs that tag);
6. publishes `ferrixd-plugin` and `ferrix-mockhost` to crates.io and the
   AssemblyScript package `ferrixd-plugin` to npm, if
   [that is switched on](#publishing-to-cratesio-and-npm).

A `workflow_dispatch` run of the workflow builds everything without
uploading anything: use it as a dry run.

## Publishing to crates.io and npm

Each registry has its own switch, a repository variable (*Settings → Secrets
and variables → Actions → Variables*). Without it the release skips that
registry. Pre-releases are never published there.

| | crates.io | npm |
|---|---|---|
| Variable, set to `true` | `PUBLISH_CRATES` | `PUBLISH_NPM` |
| Secret for the first version | `CARGO_REGISTRY_TOKEN` | `NPM_TOKEN` |
| GitHub environment of the job | `crates-io` | `npm` |

Both registries support *trusted publishing*: GitHub vouches for the
workflow, and no token is stored. It can only be set up for a package that
exists, so the first version needs a token:

1. Create a crates.io token with the scopes `publish-new` and
   `publish-update`, and an npm granular access token that may publish new
   packages without a one-time password. Give both a short lifetime, and save
   them as the secrets above.
2. Set both variables to `true` and publish the release.
3. In the settings of the two crates, add a trusted publisher: GitHub,
   repository `ferrixd/ferrixd-plugin-sdk`, workflow `release.yml`,
   environment `crates-io`. Delete `CARGO_REGISTRY_TOKEN` and revoke it.
4. For npm, do the same with the environment `npm` **when the next release is
   ready**: npm drops a trusted publisher that has not published within two
   days. Under *Allowed actions*, select `npm publish`; by default only staged
   publishing is allowed
   ([npm's documentation](https://docs.npmjs.com/trusted-publishers)). Then
   delete `NPM_TOKEN`, revoke it, and publish the release.

The workflow uses trusted publishing whenever the secret is missing. While the
secret exists, it uses the token, and a crate that only accepts trusted
publishing refuses that with *403 Forbidden*: delete the secret before the
release.

To approve each publication by hand, add required reviewers to the two
environments (*Settings → Environments*).

A published version can be yanked or deprecated but not replaced. If a job
fails half-way, re-run it: `scripts/publish-packages.sh` skips what the
registry already has.

## Checklist

```sh
# 1. Bump the version in both places, then refresh Cargo.lock.
$EDITOR Cargo.toml assemblyscript/package.json
cargo check --workspace

# 2. Record what changed: move [Unreleased] into a new ## [X.Y.Z] — date section.
$EDITOR CHANGELOG.md

# 3. Run the gates CI runs.
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
eval "$(scripts/install-toolchains.sh)" && STRICT=1 scripts/test-all.sh
scripts/publish-packages.sh crates --dry-run
scripts/publish-packages.sh npm --dry-run

# 4. Merge to main, then publish the release (this tags main's HEAD).
gh release create vX.Y.Z --title "ferrixd-plugin-sdk vX.Y.Z" \
  --notes-file <(awk '/^## \[X.Y.Z\]/{f=1;next} /^## \[|^\[/{f=0} f' CHANGELOG.md)
```

## Versioning

[Semantic versioning](https://semver.org/). Within 1.x:

- every SDK keeps its public API source-compatible; additions are minor
  releases, fixes patch releases;
- the SDKs track ferrixd **plugin ABI 6**. Support for a newer ABI that stays
  backward compatible (new imports or hooks) arrives in a minor release; an
  ABI that breaks plugins would mean a new major version of this SDK;
- `ferrix-mockhost`'s commands and its JSON output only gain fields.
