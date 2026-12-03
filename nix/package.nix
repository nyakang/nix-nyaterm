{
  lib,
  rustPlatform,
  pkg-config,
  wrapGAppsHook3,
  copyDesktopItems,
  makeDesktopItem,
  cmake,
  ffmpeg_8,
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
# application and the helper processes it spawns, and every frontend asset is
# embedded by `rust-embed` at compile time. There is no pnpm/Node build step and
# no separate sidecar crate to package.
let
  cargoToml = builtins.fromTOML (builtins.readFile "${nyaterm-src}/Cargo.toml");
  version = cargoToml.workspace.package.version;
  hasAndroidHelper = lib.elem "crates/nyaterm-android-helper" cargoToml.workspace.default-members;
  # Match the helper's H.264-only decoder surface. ffmpeg-next 8.x requires
  # libavformat headers even though no demuxers or protocols are used.
  androidFfmpeg =
    (ffmpeg_8.override {
      withHeadlessDeps = false;
      withSmallDeps = false;
      withFullDeps = false;
      withGPL = false;
      withVersion3 = false;
      buildAvcodec = true;
      buildAvformat = true;
      buildAvutil = true;
      buildSwscale = true;
    }).overrideAttrs
      (old: {
        configureFlags = old.configureFlags ++ [
          "--disable-autodetect"
          "--disable-everything"
          "--enable-decoder=h264"
          "--enable-parser=h264"
        ];
        # Upstream's `check` target assumes a full build: `make check` also
        # builds `alltools` and the example programs, and those link against
        # libavdevice, libavfilter and libswresample, which this minimal
        # configuration does not build. `libavutil`'s own test programs are
        # gated on CONFIG_PIXELUTILS, which `--disable-everything` turns off,
        # so the suite fails before it can test anything either way. The
        # package-level check in flake.nix verifies the shared libraries and the
        # helper binary that actually get used.
        doCheck = false;
      });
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
in
rustPlatform.buildRustPackage {
  pname = "nyaterm";
  inherit version src;

  # The dependency graph is pinned by `Cargo.lock`, but it also contains git
  # dependencies (gpui, russh, IronRDP, ...) whose trees have no checksum in the
  # lock file, so the vendored sources are fetched as one fixed-output
  # derivation. scripts/update-upstream.sh adopts the hash Nix reports.
  cargoHash = "sha256-AoLKVBQMnCjeNp/kXO4SJrRBaUbhOiqj8JyJrnBZu3c=";

  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook3
    copyDesktopItems
    # aws-lc-sys configures its C build with CMake. Only the CMake *tool* is
    # wanted here: cargo owns the configure and build phases.
    cmake
  ]
  ++ lib.optional hasAndroidHelper rustPlatform.bindgenHook;

  dontUseCmakeConfigure = true;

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
    # Hardware security keys (added in 2.0.9) go through `authenticator`, whose
    # `libudev-sys` build script probes pkg-config for `libudev.pc`. `udev` is the
    # systemd libs build that ships it; nothing else in the graph pulls it in.
    udev
  ]
  ++ lib.optional hasAndroidHelper androidFfmpeg;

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
        "System"
        "TerminalEmulator"
      ];
      mimeTypes = [
        "x-scheme-handler/nyaterm"
        "x-scheme-handler/ssh"
        "x-scheme-handler/telnet"
      ];
      startupWMClass = "nyaterm";
    })
  ];

  # `nyaterm` spawns its MCP, RDP, VNC and Android helpers from its own directory,
  # so all helper binaries must stay in $out/bin. Nix retains the Android
  # helper's FFmpeg runtime libraries through its ELF RPATH.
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
