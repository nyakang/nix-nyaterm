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

The package supports `x86_64-linux` and `aarch64-linux`. It ships the application together with the helper processes it spawns, a desktop entry, icons, and handlers for `nyaterm://`, `ssh://`, and `telnet://`. Through 2.0.8 those helpers are `nyaterm-mcp`, `nyaterm-rdp-helper`, `nyaterm-vnc-helper`, and `nyaterm-android-helper` (from 2.0.5); 2.0.9 releases the RDP, VNC and Android components separately, installing them from Plugins at runtime, so the package then carries `nyaterm` and `nyaterm-mcp` only.

NyaTerm 2.x is a pure-Rust GPUI application: the UI assets and translation catalogs are embedded in the binary, so the package has no separate frontend or sidecar outputs. All the binaries live in `$out/bin` because the application resolves its helpers next to its own executable.

The build links OpenSSL, which FTP/FTPS support pulls in through `suppaftp`'s `native-tls` feature.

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

## Native components (RDP, VNC, SPICE, Android)

Up to v2.0.8 the helper binaries were cargo default members, so this package built
and shipped them. From v2.0.9 they are released separately: NyaTerm downloads a
signed component from `downloads.nyaterm.app` when a plugin is installed and keeps
it in its user data directory. Those components are prebuilt glibc binaries whose
interpreter is `/lib64/ld-linux-x86-64.so.2`, which stock NixOS does not provide, so
a remote-desktop or Android session fails to start until that loader exists:

```nix
programs.nix-ld.enable = true;
```

With that enabled the components run unmodified, and nothing else is needed for
SPICE either: it ships its own client and GStreamer libraries and loads them from
the component directory rather than from the system.

To use helpers you built yourself instead, set `NYATERM_VNC_HELPER`,
`NYATERM_RDP_HELPER`, `NYATERM_SPICE_HELPER`, or `NYATERM_ANDROID_HELPER` to the
executable. An override is taken ahead of any installed component and skips the
component signature check, so a wrapper is the way to point NyaTerm at helpers Nix
compiled.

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

It advances the pin to the newest stable `vX.Y.Z` release of the line the package is written for (`v2`, so `v2.x.y`); pre-release tags are skipped and a pin on any other line is refused rather than moved. It refreshes `flake.lock`, then adopts the vendored-dependency hash Nix reports until the build is clean. Anything else that fails the build is reported as-is instead of being patched around. It finally builds `.#checks.<system>.nyaterm`, which asserts the package outputs, so a bump that loses a helper binary or an icon fails the run instead of reaching a pull request.

A pin that is a full commit SHA is the one other accepted shape: it is used while `main` carries a change that no release contains yet, as the `NYATERM_PACKAGE_MANAGER` support was before the next release. The script moves that pin to a release only when a clone of upstream shows the release contains the commit, and otherwise keeps it and says why; upstream squashes a release before tagging it, so a tag usually points at a different commit and a release chosen by tag alone could predate the change. A commit a tag does point at is normalized to that tag. A commit that upstream can no longer fetch, a partial SHA, a branch name, or another repository is a hard error, so a green run can never mean the script silently stopped understanding the pin.

The pin decisions are covered by `scripts/tests/update-upstream-test.sh`, which runs the real script against a throwaway repository with stubbed `git` and `nix`, so a change to that logic is checked without network or build. It runs in CI next to the flake check.

The upstream `Publish Nix update` workflow dispatches `Update NyaTerm` on this
repository's `main` branch after a stable release is published. It requires an
upstream repository secret named `NIX_UPDATE_TOKEN` with **Actions: write** on
`nyakang/nix-nyaterm`. The weekly schedule (Monday at 03:17 UTC) and manual
`workflow_dispatch` remain available as fallbacks. The updater follows the latest
stable release in its supported major line; it does not merge the resulting PR.

For source revisions containing `nyaterm-android-helper` (v2.0.5 and newer), the package supplies FFmpeg 8 libraries and the bindgen build hook. FFmpeg enables only H.264 decoding/parsing and pixel scaling, with network, GPL components and external codecs disabled. That minimal configuration cannot run upstream's `make check`, which also builds the `alltools` programs and the examples against libraries this configuration does not build, so the FFmpeg derivation sets `doCheck = false`; the package-level output check in `flake.nix` covers what is actually shipped. FFmpeg's shared libraries remain in the Nix runtime closure, and the output check demands the Android helper for the releases that still build it.

The weekly run is not idle while the pin is a commit: a separate `verify-pin` job builds, on both architectures, the pin of the branch the run comes from, so an unreachable revision or a dependency that no longer compiles fails the run in the same week. It is a cache hit whenever the pin has not moved.

`Update NyaTerm` opens a pull request when a bump lands, so the usual workflow is review and merge. It always pushes to the fixed branch `chore/update-nyaterm` and reuses the open pull request on that branch rather than opening duplicates, so an unmerged bump simply gets refreshed. Because a pull request created with the default `GITHUB_TOKEN` does not trigger `pull_request` workflows, that workflow builds both architectures itself before opening the pull request. The build must pass before an update is committed or a pull request is opened; a release with an incompatible source layout needs a package-expression update rather than a hash change.

The source pin, `flake.lock`, and the vendored `cargoHash` change on a release bump. The package version comes from the workspace `Cargo.toml`, and the dependency graph comes from the upstream `Cargo.lock`, so neither is copied into this repository. Three caveats worth knowing:

- The pin must build the whole default workspace: `crates/nyaterm-app` produces `nyaterm` and `crates/nyaterm-mcp` produces `nyaterm-mcp`. The in-tree helper crates -- `nyaterm-rdp-helper`, `nyaterm-vnc-helper`, and `nyaterm-android-helper` from v2.0.5 -- must stay cargo default members for as long as the release ships them; v2.0.9 moves all three to separately released components installed from Plugins at runtime, which is why the output check in `flake.nix` demands a helper only while its crate is in the pinned source; [Native components](#native-components-rdp-vnc-spice-android) covers what replaces them on NixOS. `nyaterm-android-helper` is also what first builds the FFmpeg-backed path in `nix/package.nix`.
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
