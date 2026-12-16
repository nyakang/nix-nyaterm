# NyaTerm for Nix

Official Nix packaging repository for [NyaTerm](https://github.com/nyakang/nyaterm).

This repository maintains the Flake, package expression, development shell, and Nix CI separately from the upstream application source.

## Install

Run without installing:

```bash
nix run github:nyakang/nix-nyaterm
```

Install into the current user's profile:

```bash
nix profile add github:nyakang/nix-nyaterm
```

The package supports `x86_64-linux` and `aarch64-linux`. It ships the application and the MCP server it spawns (`nyaterm` and `nyaterm-mcp`), a desktop entry, icons, and handlers for `nyaterm://`, `ssh://`, `mosh://`, `et://`, and `telnet://`. The native protocol components - RDP, VNC, SPICE, Android, X11 and browser - are released separately since 2.1.0 and are installed from the application's own Plugins UI instead of this package.

NyaTerm 2.x is a pure-Rust GPUI application: the UI assets and translation catalogs are embedded in the binary, so the package has no separate frontend or sidecar outputs. Both binaries live in `$out/bin` because the application resolves `nyaterm-mcp` next to its own executable.

The build links OpenSSL, which FTP/FTPS support pulls in through `suppaftp`'s `native-tls` feature, and libudev, which the FIDO2/security-key support added in 2.1.0 pulls in through `authenticator`'s `libudev-sys`. It also needs Rust 1.100: NyaTerm 2.1.2 links GPUI 0.3, whose `std::ops::DropGuard` only stabilised in that release, so the package takes `rust_1_100` from nixpkgs instead of the default `rustPlatform`.

The build bakes `NYATERM_PACKAGE_MANAGER=nix` into the binary, which makes Nix the owner of the update channel: the in-app updater hides its update entry, the tray menu drops the update action, and the About dialog reports the package manager.

The default package does not contain a GitHub OAuth Client ID, so GitHub Gist Device Flow authorization is unavailable unless you override `githubGistClientId`. WebDAV and S3 sync do not require this setting. Termius credential import uses Secret Service; provide a Secret Service implementation in your desktop environment if you need that import path.

## Use the package in NixOS or Home Manager

Add the repository as a flake input and import its overlay:

```nix
inputs.nix-nyaterm.url = "github:nyakang/nix-nyaterm";

nixpkgs.overlays = [ inputs.nix-nyaterm.overlays.default ];
environment.systemPackages = [ pkgs.nyaterm ];
```

For Home Manager, use `home.packages` instead of `environment.systemPackages`:

```nix
inputs.nix-nyaterm.url = "github:nyakang/nix-nyaterm";

nixpkgs.overlays = [ inputs.nix-nyaterm.overlays.default ];
home.packages = [ pkgs.nyaterm ];
```

To enable GitHub Gist Device Flow, pass the public OAuth Client ID while overriding the package:

```nix
pkgs.nyaterm.override { githubGistClientId = "your_client_id"; }
```

## Development shell

Clone this repository and enter its development shell to get the Rust toolchain plus the GPUI, GTK, Wayland/X11, and font dependencies:

```bash
nix develop
```

Then work in a clone of the NyaTerm source repository from the shell. There is no Node or pnpm step in 2.x.

## Updating to a new NyaTerm release

The source stays pinned so builds remain reproducible, so something has to move that pin. One command does it:

```bash
./scripts/update-upstream.sh          # update the working tree, leave the commit to you
./scripts/update-upstream.sh --commit # update and commit (managed files must be clean)
```

It advances the pin to the newest stable `vX.Y.Z` release of the line the package is written for (`v2`, so `v2.x.y`); pre-release tags are skipped and a pin on any other line is refused rather than moved. It refreshes `flake.lock`, then adopts the vendored-dependency hash Nix reports until the build is clean. Anything else that fails the build is reported as-is instead of being patched around. It finally builds `.#checks.<system>.nyaterm`, which asserts the package outputs, so a bump that loses one of the shipped binaries or an icon fails the run instead of reaching a pull request.

A pin that is a full commit SHA is the one other accepted shape: it is used while `main` carries a change that no release contains yet, as the `NYATERM_PACKAGE_MANAGER` support was before the next release. The script moves that pin to a release only when a clone of upstream shows the release contains the commit, and otherwise keeps it and says why; upstream squashes a release before tagging it, so a tag usually points at a different commit and a release chosen by tag alone could predate the change. A commit a tag does point at is normalized to that tag. A commit that upstream can no longer fetch, a partial SHA, a branch name, or another repository is a hard error, so a green run can never mean the script silently stopped understanding the pin.

The pin decisions are covered by `scripts/tests/update-upstream-test.sh`, which runs the real script against a throwaway repository with stubbed `git` and `nix`, so a change to that logic is checked without network or build. It runs in CI next to the flake check.

The upstream `Publish Nix update` workflow dispatches `Update NyaTerm` on this
repository's `main` branch after a stable release is published. It requires an
upstream repository secret named `NIX_UPDATE_TOKEN` with **Actions: write** on
`nyakang/nix-nyaterm`. The weekly schedule (Monday at 03:17 UTC) and manual
`workflow_dispatch` remain available as fallbacks. The updater follows the latest
stable release in its supported major line; it does not merge the resulting PR.

Since 2.1.0 the native protocol helpers are no longer part of the application workspace. Upstream builds and signs them in the separate `nyakang/nyaterm-plugins` repository and publishes them as native components, which the application downloads from its Plugins UI into its own data directory. Upstream's own Linux packages ship the application and MCP only, and so does this one: `nix/package.nix` no longer needs FFmpeg, an Android helper or the bindgen build hook. The components are upstream-built Linux binaries, so on NixOS a component that fails to start is usually failing to resolve its dynamic dependencies; `programs.nix-ld` is the general fix for that, and it is not something this package can pre-empt.

The weekly run is not idle while the pin is a commit: a separate `verify-pin` job builds, on both architectures, the pin of the branch the run comes from, so an unreachable revision or a dependency that no longer compiles fails the run in the same week. It is a cache hit whenever the pin has not moved.

`Update NyaTerm` opens a pull request when a bump lands, so the usual workflow is review and merge. It always pushes to the fixed branch `chore/update-nyaterm` and reuses the open pull request on that branch rather than opening duplicates, so an unmerged bump simply gets refreshed. Because a pull request created with the default `GITHUB_TOKEN` does not trigger `pull_request` workflows, that workflow builds both architectures itself before opening the pull request. The build must pass before an update is committed or a pull request is opened; a release with an incompatible source layout needs a package-expression update rather than a hash change.

The source pin, `flake.lock`, and the vendored `cargoHash` change on a release bump. The package version comes from the workspace `Cargo.toml`, and the dependency graph comes from the upstream `Cargo.lock`, so neither is copied into this repository. Four caveats worth knowing:

- The pin must build cargo's default members: `crates/nyaterm-app` produces `nyaterm` and `nyaterm-mcp` produces `nyaterm-mcp`. Since 2.1.0 the native protocol helpers are no longer workspace members - they are built, signed and published as native components from `nyakang/nyaterm-plugins` - so `nix/package.nix` supplies no FFmpeg, Android or bindgen inputs any more. A revision that stops building either default member cannot be packaged.
- Since 2.1.2 `Cargo.lock` names upstream forks instead of crates.io for several crates, and one of those workspaces cannot be queried by the helper `fetchCargoVendor` uses: cargo rejects `gpui-kit` because a member overrides an inherited `default-features`. Vendoring therefore runs through `nix/cargo-deps.nix`, which is `fetchCargoVendor` with a helper patched to read the crate manifest when the metadata query fails. The hash stays a hash of the download staging directory, so `scripts/update-upstream.sh` keeps adopting it unchanged.
- `v2.0.0-preview.*` tags are skipped as pre-releases. Moving between major lines is deliberate: the updater never crosses one, so a v3 rewrite would need the pin moved by hand with `nix/package.nix` adapted first.
- Tag `v2.0.0` predates the change that makes the binary honor `NYATERM_PACKAGE_MANAGER`. That is why the pin spent one release cycle as the `main` commit carrying it instead of the tag; `v2.0.1` and later releases contain it, so the pin is a plain release tag again.

## Maintainer note

`nyaterm-src` pins a release tag; `scripts/update-upstream.sh` moves it to the newest stable `v2.x.y` release, refreshes `flake.lock` and adopts the new `cargoHash` in the same run.

Local work does not need a pin change; override the input at build time:

```bash
nix build .#nyaterm --override-input nyaterm-src github:nyakang/nyaterm/main --no-write-lock-file
nix build .#nyaterm --override-input nyaterm-src path:/path/to/nyaterm --no-write-lock-file
```

An override whose `Cargo.lock` matches the pin reuses the committed `cargoHash`; a branch that changes the dependency graph needs the hash refreshed first.
