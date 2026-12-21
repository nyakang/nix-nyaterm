{
  pkgs,
  lib,
  # NyaTerm 2.1.2 links GPUI 0.3, which uses `std::ops::DropGuard`: a library
  # feature that only stabilised in Rust 1.100. Upstream's rust-toolchain.toml
  # names 1.100.1, and nixpkgs' default `rustPlatform` lags behind, so take the
  # versioned toolchain instead of the default one.
  rust_1_100,
  pkg-config,
  wrapGAppsHook3,
  copyDesktopItems,
  makeDesktopItem,
  cmake,
  gtk3,
  glib,
  dbus,
  libayatana-appindicator,
  fontconfig,
  freetype,
  libx11,
  libxcb,
  libxkbcommon,
  libxext,
  wayland,
  vulkan-loader,
  xdg-utils,
  cacert,
  openssl,
  udev,
  nyaterm-src,
  githubGistClientId ? null,
}:

# NyaTerm 2.x is a pure-Rust GPUI application: one Cargo workspace builds the
# application and its MCP server, and every frontend asset is embedded by
# `rust-embed` at compile time. There is no pnpm/Node build step.
#
# Since 2.1.0 the native protocol helpers (RDP, VNC, SPICE, Android, X11,
# browser) are no longer workspace members: upstream builds and signs them in
# the separate `nyakang/nyaterm-plugins` repository and publishes them as native
# components, which the application installs from its Plugins UI into its own
# data directory. This package therefore ships the same two binaries as
# upstream's official Linux packages (see `scripts/release/package_native.py`,
# "Only MCP is part of the base application") and leaves component installation
# to the application.
let
  cargoToml = builtins.fromTOML (builtins.readFile "${nyaterm-src}/Cargo.toml");
  pname = "nyaterm";
  version = cargoToml.workspace.package.version;
  src = lib.cleanSourceWith {
    src = nyaterm-src;
    filter =
      path: type:
      let
        baseName = baseNameOf path;
      in
      !(
        baseName == "target"
        || baseName == ".git"
        || baseName == "result"
        || lib.hasPrefix "result-" baseName
        # Upstream keeps untracked reference checkouts in `temp/` (see the
        # `exclude` list in its Cargo.toml). The pinned source never contains it;
        # pruning it here keeps a local `path:` checkout from changing what the
        # build sees. Nix copies the input tree into the store before this filter
        # runs, so this trims the build, not that initial copy.
        || baseName == "temp"
      );
  };
  icons = "${src}/crates/nyaterm-app/resources/icons";

  # Hash of the vendored-sources fixed-output derivation built by
  # nix/cargo-deps.nix. It is not a `cargoHash` for `fetchCargoVendor`, but the
  # same value with the same meaning (the NAR hash of the download staging
  # directory), so scripts/update-upstream.sh adopts it from Nix's report and
  # this stays the one hash to bump on an upstream update.
  cargoHash = "sha256-v3B+Jqrb65wtxIwtBL5C+N8W+Y81sP1HX87IjuF3GFI=";
  rustPlatform = rust_1_100.packages.stable.rustPlatform;
in
rustPlatform.buildRustPackage {
  inherit pname version src;

  # The dependency graph is pinned by `Cargo.lock`, but it also contains git
  # dependencies (gpui, russh, IronRDP, ...) whose trees have no checksum in the
  # lock file, so the vendored sources are fetched as one fixed-output
  # derivation. nix/cargo-deps.nix is the vendoring pipeline itself; the comment
  # there explains why `fetchCargoVendor` needs a patched helper on 2.1.2.
  cargoDeps = pkgs.callPackage ./cargo-deps.nix {
    inherit
      pname
      version
      src
      cargoHash
      ;
  };

  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook3
    copyDesktopItems
    # aws-lc-sys configures its C build with CMake. Only the CMake *tool* is
    # wanted here: cargo owns the configure and build phases.
    cmake
    # Building aws-lc-sys from source generates its bindings.
    rustPlatform.bindgenHook
  ];

  dontUseCmakeConfigure = true;

  # The rustPlatform hook points aws-lc-sys at a system-installed AWS-LC,
  # which NixOS does not have; the useful thing is aws-lc-sys' own vendored
  # copy. Other nixpkgs packages that build from source unset it the same way.
  preBuild = ''
    unset AWS_LC_SYS_USE_SYSTEM
  '';

  buildInputs = [
    # GPUI renderer, windowing and font backend.
    fontconfig
    freetype
    libx11
    libxcb
    libxkbcommon
    libxext
    wayland
    # Tray icon and native menu integration.
    gtk3
    glib
    libayatana-appindicator
    # `keyring`'s sync-secret-service feature links libdbus through libdbus-sys.
    # It resolves today only because gtk3 propagates at-spi2-core, which
    # propagates dbus; name the input here instead of depending on that chain.
    dbus
    # FTP/FTPS support (added in 2.0.7) goes through `suppaftp`'s native-tls
    # feature, which is openssl-sys. Upstream's CI installs libssl-dev for it.
    openssl
    # Security-key (FIDO2) support added in 2.1.0 pulls in `authenticator`,
    # whose libudev-sys build script probes `libudev.pc`. Upstream's manual
    # build instructions list libudev-dev alongside the other -dev packages.
    udev
  ];

  # Baked into `nyaterm_core::packaging` at compile time: the Nix package owns
  # the update channel, so the application hides its in-app updater and reports
  # the package manager in the About dialog instead of offering an update it
  # cannot apply to a read-only /nix/store installation.
  NYATERM_PACKAGE_MANAGER = "nix";
  NYATERM_GITHUB_GIST_CLIENT_ID = lib.optionalString (githubGistClientId != null) githubGistClientId;

  desktopItems = [
    (makeDesktopItem {
      name = "nyaterm";
      desktopName = "NyaTerm";
      comment = "GPU-accelerated SSH client and terminal workspace";
      exec = "nyaterm %U";
      icon = "nyaterm";
      categories = [
        "Network"
        "TerminalEmulator"
      ];
      # The application sets its X11 WM_CLASS class to `NyaTerm` and its
      # instance to the desktop id (`crates/nyaterm-desktop/src/platform/linux.rs`);
      # StartupWMClass is matched against the class, not the instance.
      startupWMClass = "NyaTerm";
      # `startupNotify` matters for the deep links below: the window takes a
      # moment to appear, so the launcher needs to know the process it started
      # is the one that will map a window.
      startupNotify = true;
      # 2.1.0 adds Eternal Terminal and Mosh sessions, and the activation parser
      # claims `et://` and `mosh://` URLs alongside `ssh://` and `telnet://`
      # (`crates/nyaterm-core/src/activation/deep_link.rs`).
      mimeTypes = [
        "x-scheme-handler/nyaterm"
        "x-scheme-handler/ssh"
        "x-scheme-handler/mosh"
        "x-scheme-handler/et"
        "x-scheme-handler/telnet"
      ];
    })
  ];

  # The application embeds its assets at compile time, so the OS icon theme needs
  # these files installed separately. Mirrors `scripts/release/linux_icons.py` in
  # the upstream tree, which installs the same five sizes into hicolor.
  postInstall = ''
    install -Dm 644 ${icons}/32x32.png $out/share/icons/hicolor/32x32/apps/nyaterm.png
    install -Dm 644 ${icons}/64x64.png $out/share/icons/hicolor/64x64/apps/nyaterm.png
    install -Dm 644 ${icons}/128x128.png $out/share/icons/hicolor/128x128/apps/nyaterm.png
    install -Dm 644 ${icons}/256x256.png $out/share/icons/hicolor/256x256/apps/nyaterm.png
    install -Dm 644 ${icons}/512x512.png $out/share/icons/hicolor/512x512/apps/nyaterm.png
  '';

  preFixup = ''
    gappsWrapperArgs+=(
      --prefix PATH : "${lib.makeBinPath [ xdg-utils ]}"
      --prefix LD_LIBRARY_PATH : "${
        lib.makeLibraryPath [
          wayland
          libxkbcommon
          vulkan-loader
          libayatana-appindicator
        ]
      }"
      --set-default SSL_CERT_FILE "${cacert}/etc/ssl/certs/ca-bundle.crt"
    )
  '';

  # The upstream suite drives a live GPUI window and real SSH/WebDAV endpoints;
  # it is not hermetic enough for the build sandbox. Upstream CI runs it.
  doCheck = false;

  meta = with lib; {
    description = "GPU-accelerated SSH client and terminal workspace";
    homepage = "https://nyaterm.app";
    license = licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "nyaterm";
  };
}
