# Nix 版 NyaTerm

[NyaTerm](https://github.com/nyakang/nyaterm) 的官方 Nix 打包仓库。

本仓库独立维护 Flake、软件包表达式、开发环境和 Nix CI，不与上游应用源码放在同一仓库中。

## 安装

无需安装，直接运行：

```bash
nix run github:nyakang/nix-nyaterm
```

安装到当前用户的 profile：

```bash
nix profile add github:nyakang/nix-nyaterm
```

软件包支持 `x86_64-linux` 和 `aarch64-linux`，并随应用一起安装它启动的 helper 进程、桌面入口、图标和 `nyaterm://`、`ssh://`、`telnet://` 协议处理器。2.0.8 及以前的 helper 是 `nyaterm-mcp`、`nyaterm-rdp-helper`、`nyaterm-vnc-helper`，以及自 2.0.5 起的 `nyaterm-android-helper`；2.0.9 把 RDP、VNC 与 Android 组件改为独立发布、由 Plugins 界面在运行时安装，因此包内只带 `nyaterm` 和 `nyaterm-mcp`。

NyaTerm 2.x 是纯 Rust 编写的 GPUI 应用：UI 资源与翻译目录在编译期嵌入二进制，因此软件包不再有独立的前端或 sidecar 输出。所有二进制都放在 `$out/bin` 下，因为应用会在自身可执行文件所在目录查找 helper。

构建会链接 OpenSSL：FTP/FTPS 支持经由 `suppaftp` 的 `native-tls` feature 引入它。

构建时会把 `NYATERM_PACKAGE_MANAGER=nix` 固化进二进制，从而由 Nix 接管更新通道：应用内更新入口隐藏、托盘菜单移除更新项、关于对话框显示包管理器。

默认软件包不包含 GitHub OAuth Client ID；除非覆盖设置 `githubGistClientId`，否则无法使用 GitHub Gist Device Flow 授权。WebDAV 和 S3 同步不需要此设置。Termius 凭据导入依赖 Secret Service；如需使用该导入功能，请确保桌面环境提供了 Secret Service 实现。

## 在 NixOS 或 Home Manager 中使用

将本仓库添加为 Flake 输入，并导入 overlay：

```nix
inputs.nix-nyaterm.url = "github:nyakang/nix-nyaterm";

nixpkgs.overlays = [ inputs.nix-nyaterm.overlays.default ];
environment.systemPackages = [ pkgs.nyaterm ];
```

在 Home Manager 中，将 `environment.systemPackages` 替换为 `home.packages`：

```nix
inputs.nix-nyaterm.url = "github:nyakang/nix-nyaterm";

nixpkgs.overlays = [ inputs.nix-nyaterm.overlays.default ];
home.packages = [ pkgs.nyaterm ];
```

若要启用 GitHub Gist Device Flow，可在覆盖软件包时传入公开的 OAuth Client ID：

```nix
pkgs.nyaterm.override { githubGistClientId = "your_client_id"; }
```

## 原生组件（RDP、VNC、SPICE、Android）

v2.0.8 及以前，这些 helper 是 cargo 的 default members，由本包编译并随包发布。从
v2.0.9 起改为独立发布：安装插件时 NyaTerm 会从 `downloads.nyaterm.app` 下载签名组件，
存放在自己的用户数据目录。这些组件是预编译的 glibc 二进制，解释器为
`/lib64/ld-linux-x86-64.so.2`，而原版 NixOS 没有这个路径，因此在启用下面的选项前，
远程桌面或 Android 会话会启动失败：

```nix
programs.nix-ld.enable = true;
```

启用后组件可原样运行；SPICE 也不需要额外配置，它自带客户端与 GStreamer 库，从组件
目录加载而不是从系统加载。

若要改用自行构建的 helper，把 `NYATERM_VNC_HELPER`、`NYATERM_RDP_HELPER`、
`NYATERM_SPICE_HELPER` 或 `NYATERM_ANDROID_HELPER` 指向对应可执行文件即可。该覆盖
优先于任何已安装组件，并跳过组件签名校验，因此用 wrapper 设置它们是把 NyaTerm 指向
Nix 编译产物的方式。

## 开发环境

克隆本仓库并进入开发环境，即可获得 Rust 工具链以及 GPUI、GTK、Wayland/X11 和字体相关依赖：

```bash
nix develop
```

随后可在该环境中使用 NyaTerm 源码仓库的克隆目录进行开发。2.x 不再有 Node/pnpm 构建步骤。

## 更新到新的 NyaTerm 版本

源码固定以保证构建可复现，因此需要有人来推进这个引用。一条命令即可完成：

```bash
./scripts/update-upstream.sh          # 更新工作区，是否提交由你决定
./scripts/update-upstream.sh --commit # 更新并提交（受管理文件需无未提交修改）
```

它会将引用推进到本包所属版本线最新的稳定版 `vX.Y.Z`（本仓库对应 `v2`，即只更新到 `v2.x.y`），并跳过 preview、beta 等预发布标签；其他版本线上的引用会被直接拒绝，而不是被改写；随后刷新 `flake.lock`，逐个采纳 Nix 报告的 vendored 依赖 hash，直到构建通过。若因其他原因构建失败，会原样报错，不会用改 hash 的方式掩盖问题。最后它会构建 `.#checks.<system>.nyaterm`，断言包内文件是否齐全，缺失 helper 或图标的版本会直接失败，不会进入 PR。

除 Release Tag 外，只接受完整 commit SHA 这一种引用形式：当 `main` 上有尚未进入任何稳定版的改动时（例如下一次发版前的 `NYATERM_PACKAGE_MANAGER` 支持），就是这种情况。只有当上游的克隆仓库能证明某个稳定版包含该 commit 时，脚本才会把引用改到该版本；否则保留 commit 引用并说明原因——上游发布前会先 squash 再打 tag，tag 通常指向另一个 commit，仅凭 tag 选版可能选到早于该改动的版本。若有 tag 正好指向该 commit，则引用改写为该 tag。若上游已取不到该 commit、或是短 SHA、分支名、其他仓库，一律报错退出，绿色的运行结果不会再掩盖脚本已无法识别的引用。

引用判定的逻辑由 `scripts/tests/update-upstream-test.sh` 覆盖：它在临时仓库中用 stub 的 `git`、`nix` 运行真实脚本，因此改动这段逻辑无需联网或构建即可验证；该测试与 flake check 一起在 CI 中运行。

上游 `Publish Nix update` 工作流会在稳定版实际发布后，触发本仓库 `main` 分支上的
`Update NyaTerm`。上游仓库需配置 `NIX_UPDATE_TOKEN` secret，授予其对
`nyakang/nix-nyaterm` 的 **Actions: write** 权限。每周一定时任务（北京时间
11:17）和手动 `workflow_dispatch` 继续作为兜底。更新器跟随支持的 major 版本线内
最新稳定版，生成的 PR 仍需 review 后合并。

源码包含 `nyaterm-android-helper`（v2.0.5 及以后）时，包会提供 FFmpeg 8 库和 bindgen
构建 hook。FFmpeg 仅启用 H.264 解码、解析和像素缩放，禁用网络、GPL 组件及外部编解码器。
这套最小配置无法通过上游的 `make check`：该目标还会构建 `alltools` 工具与示例程序，
而它们链接的 libavdevice、libavfilter、libswresample 在此配置下并未构建，因此 FFmpeg
derivation 设置 `doCheck = false`；实际产物的完整性由 `flake.nix` 中的输出检查保证。
动态库由 Nix 的运行时依赖闭包保留，输出检查也只在源码仍构建 Android helper 时才
要求它存在。

引用为 commit 时每周任务并非空转：独立的 `verify-pin` 任务会在两个架构上构建本次运行所属分支的引用，因此 revision 失效或依赖无法编译都会在同一周内让该次运行失败。引用未变动时这只是缓存命中。

有版本更新时，`Update NyaTerm` 会自动开 Pull Request，因此日常只需 review 后 merge。该工作流始终推送到固定分支 `chore/update-nyaterm`，并复用该分支上已有的 Pull Request 而非重复创建，因此未合并的更新只会被刷新，不会堆积多个 PR。由于使用默认 `GITHUB_TOKEN` 创建的 Pull Request 不会触发 `pull_request` 工作流，该工作流会在开 PR 前自行完成双架构构建。构建通过后才会提交或开 PR；若新版本的源码结构不兼容，需要先调整 package 表达式，不能只改 hash。

升级时会更新源码引用、`flake.lock` 和 vendored 依赖的 `cargoHash`。版本号取自上游 workspace `Cargo.toml`，依赖图直接来自上游 `Cargo.lock`，两者都不需要复制进本仓库。有三点需要注意：

- 该引用必须能构建整个默认 workspace：`crates/nyaterm-app` 产出 `nyaterm`，`crates/nyaterm-mcp` 产出 `nyaterm-mcp`；只要某个版本仍在源码里附带 helper，`nyaterm-rdp-helper`、`nyaterm-vnc-helper`（以及自 v2.0.5 起的 `nyaterm-android-helper`）就必须继续是 cargo 的 default members。v2.0.9 把这三者全部移出，改为独立发布、由 Plugins 安装的组件，因此 `flake.nix` 的输出检查只在该 crate 仍存在于所引用源码时才要求对应 helper；它们在 NixOS 上如何补上，见上文「原生组件」一节。`nyaterm-android-helper` 也是 `nix/package.nix` 中 FFmpeg 路径首次真正被构建的原因。
- `v2.0.0-preview.*` 预发布标签会被跳过。跨 major 版本线是有意为之：更新脚本不会跨越 major，v3 这类重写需要先手工修改引用并调整 `nix/package.nix`。
- `v2.0.0` 早于让二进制读取 `NYATERM_PACKAGE_MANAGER` 的改动。正因为如此，引用曾有一个发布周期是携带该改动的 `main` commit 而非 tag；从 `v2.0.1` 起各版本都包含该改动，因此引用重新是普通的 Release Tag。

## 维护者说明

`nyaterm-src` 固定引用一个 Release Tag；`scripts/update-upstream.sh` 会把引用推进到该版本线最新的稳定 `v2.x.y`，同时刷新 `flake.lock` 并在同一次运行中采纳新的 `cargoHash`。

本地开发无需修改引用，构建时覆盖输入即可：

```bash
nix build .#nyaterm --override-input nyaterm-src github:nyakang/nyaterm/main --no-write-lock-file
nix build .#nyaterm --override-input nyaterm-src path:/path/to/nyaterm --no-write-lock-file
```

若覆盖后的源码 `Cargo.lock` 与固定引用一致，会复用已提交的 `cargoHash`；改动了依赖图的分支需要先刷新 hash。
