# Vendored dependencies of NyaTerm.
#
# `rustPlatform.fetchCargoVendor` is not used as-is: since 2.1.2 `Cargo.lock`
# pulls several crates from upstream forks instead of crates.io, so the git trees
# have to be fetched, and to vendor a crate out of such a tree the helper asks
# `cargo metadata` for its manifest. Cargo refuses the `gpui-kit` workspace
# because one of its members overrides an inherited `default-features`:
#
#   error inheriting `gpui` from workspace root manifest's
#   `workspace.dependencies.gpui`: `default-features = false` cannot override
#   workspace's `default-features`
#
# Only that metadata query fails; the crate itself builds fine. The helper is
# therefore wrapped so it falls back to reading the crate's own manifest (see
# fetch-cargo-vendor-util.py) — wrapped, not patched, because a source patch
# depends on hunk context that differs between nixpkgs channels, and this
# expression is meant to work on whatever channel a downstream flake pins it
# to.
#
# The two stages mirror `fetchCargoVendor` exactly: the downloads are one
# fixed-output derivation, and the vendor directory is derived from it. That
# keeps the hash in nix/package.nix a hash of the *staging* directory, which is
# what scripts/update-upstream.sh adopts from Nix's report.
{
  pkgs,
  lib,
  stdenvNoCC,
  runCommand,
  writers,
  python3,
  cargo,
  gitMinimal,
  nix-prefetch-git,
  cacert,
  pname,
  version,
  src,
  cargoHash,
}:

let
  # Same cycle break as nixpkgs' fetchCargoVendor: drop mypyc from
  # charset-normalizer so the requests -> charset-normalizer -> mypy ->
  # ast-serialize -> fetchCargoVendor bootstrap cycle closes.
  #
  # `withMypyc` only exists in nixpkgs-unstable. A downstream flake that pins
  # this input to a stable channel (`inputs.nixpkgs.follows = "nixpkgs"`, where
  # charset-normalizer is 3.4.x) has no such argument, and passing it fails
  # with "called with unexpected argument 'withMypyc'". Ask the expression for
  # its own arguments instead of assuming the channel.
  charsetNormalizerArgs = builtins.functionArgs (
    import (pkgs.path + "/pkgs/development/python-modules/charset-normalizer/default.nix")
  );

  python3Packages =
    python3.pkgs
    // lib.optionalAttrs (charsetNormalizerArgs ? withMypyc) {
      requests = python3.pkgs.requests.override {
        charset-normalizer = python3.pkgs.charset-normalizer.override {
          withMypyc = false;
        };
      };
    };

  nix-prefetch-git' = nix-prefetch-git.override {
    git = gitMinimal;
    # Cargo does not handle git-lfs, and dropping it avoids the
    # nix-prefetch-git -> git-lfs -> asciidoctor -> ruby -> fetchCargoVendor cycle.
    git-lfs = null;
  };

  # nixpkgs' helper, unpatched.
  fetchCargoVendorUtilUpstream = writers.writePython3Bin "fetch-cargo-vendor-util-upstream" {
    libraries =
      with python3Packages;
      [
        requests
        tomli-w
      ]
      ++ requests.optional-dependencies.socks;
    flakeIgnore = [
      "E501"
    ];
  } (builtins.readFile (pkgs.path + "/pkgs/build-support/rust/fetch-cargo-vendor-util.py"));

  # The same helper with a manifest fallback, wrapped rather than patched: see
  # nix/fetch-cargo-vendor-util.py. A source patch would have to match hunk
  # context that differs between nixpkgs channels, which is exactly what broke
  # for a downstream configuration pinning this input to a stable channel.
  # Both scripts share one interpreter and library set, since the wrapper
  # `runpy`s the upstream helper in-process.
  fetchCargoVendorUtil =
    writers.writePython3Bin "fetch-cargo-vendor-util"
      {
        libraries =
          with python3Packages;
          [
            requests
            tomli-w
          ]
          ++ requests.optional-dependencies.socks;
        flakeIgnore = [
          "E501"
        ];
      }
      (
        builtins.replaceStrings
          [ "@upstream@" ]
          [ "${fetchCargoVendorUtilUpstream}/bin/fetch-cargo-vendor-util-upstream" ]
          (builtins.readFile ./fetch-cargo-vendor-util.py)
      );

  replaceWorkspaceValues = writers.writePython3Bin "replace-workspace-values" {
    libraries = with python3Packages; [
      tomli
      tomli-w
    ];
    flakeIgnore = [
      "E501"
      "W503"
    ];
  } (builtins.readFile (pkgs.path + "/pkgs/build-support/rust/replace-workspace-values.py"));

  # Download every crates.io archive and git tree named by `Cargo.lock`.
  vendorStaging = stdenvNoCC.mkDerivation {
    name = "${pname}-${version}-vendor-staging";
    inherit version src;

    impureEnvVars = lib.fetchers.proxyImpureEnvVars;

    nativeBuildInputs = [
      fetchCargoVendorUtil
      cacert
      nix-prefetch-git'
    ];

    buildPhase = ''
      runHook preBuild
      fetch-cargo-vendor-util create-vendor-staging ./Cargo.lock "$out"
      runHook postBuild
    '';

    strictDeps = true;
    dontConfigure = true;
    dontInstall = true;
    # The output is consumed as data; stripping or patching it would only make
    # the hash depend on the fixup hooks of the day.
    dontFixup = true;

    outputHash = cargoHash;
    outputHashMode = "recursive";
  };
in
# Turn the downloaded trees into a `cargo vendor` layout: every archive unpacked
# under `source-registry-0`, every git tree under `source-git-N`, plus the
# `.cargo/config.toml` source replacement.
runCommand "${pname}-${version}-vendor"
  {
    inherit vendorStaging;
    nativeBuildInputs = [
      fetchCargoVendorUtil
      cargo
      replaceWorkspaceValues
    ];
    strictDeps = true;
  }
  ''
    fetch-cargo-vendor-util create-vendor "$vendorStaging" "$out"
  ''
