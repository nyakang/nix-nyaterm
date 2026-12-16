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

软件包支持 `x86_64-linux` 和 `aarch64-linux`，并随应用一起安装它启动的 MCP 服务（`nyaterm` 与 `nyaterm-mcp`）、桌面入口、图标，以及 `nyaterm://`、`ssh://`、`mosh://`、`et://`、`telnet://` 协议处理器。原生协议组件（RDP、VNC、SPICE、Android、X11、浏览器）自 2.1.0 起改为独立签名的发布物，由应用内的「插件」界面下载安装，不再随本包分发。

NyaTerm 2.x 是纯 Rust 编写的 GPUI 应用：UI 资源与翻译目录在编译期嵌入二进制，因此软件包不再有独立的前端或 sidecar 输出。两个二进制都放在 `$out/bin` 下，因为应用会在自身可执行文件所在目录查找 `nyaterm-mcp`。

构建会链接 OpenSSL 与 libudev：前者由 FTP/FTPS 支持经由 `suppaftp` 的 `native-tls` feature 引入，后者由 2.1.0 新增的 FIDO2/安全密钥支持经由 `authenticator` 的 `libudev-sys` 引入。另外需要 Rust 1.100：NyaTerm 2.1.2 链入的 GPUI 0.3 使用了 `std::ops::DropGuard`，该特性到 1.100 才稳定，因此包内改用 nixpkgs 的 `rust_1_100`，而非默认 `rustPlatform`。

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

它会将引用推进到本包所属版本线最新的稳定版 `vX.Y.Z`（本仓库对应 `v2`，即只更新到 `v2.x.y`），并跳过 preview、beta 等预发布标签；其他版本线上的引用会被直接拒绝，而不是被改写；随后刷新 `flake.lock`，逐个采纳 Nix 报告的 vendored 依赖 hash，直到构建通过。若因其他原因构建失败，会原样报错，不会用改 hash 的方式掩盖问题。最后它会构建 `.#checks.<system>.nyaterm`，断言包内文件是否齐全，缺失所发布的二进制或图标的版本会直接失败，不会进入 PR。

除 Release Tag 外，只接受完整 commit SHA 这一种引用形式：当 `main` 上有尚未进入任何稳定版的改动时（例如下一次发版前的 `NYATERM_PACKAGE_MANAGER` 支持），就是这种情况。只有当上游的克隆仓库能证明某个稳定版包含该 commit 时，脚本才会把引用改到该版本；否则保留 commit 引用并说明原因——上游发布前会先 squash 再打 tag，tag 通常指向另一个 commit，仅凭 tag 选版可能选到早于该改动的版本。若有 tag 正好指向该 commit，则引用改写为该 tag。若上游已取不到该 commit、或是短 SHA、分支名、其他仓库，一律报错退出，绿色的运行结果不会再掩盖脚本已无法识别的引用。

引用判定的逻辑由 `scripts/tests/update-upstream-test.sh` 覆盖：它在临时仓库中用 stub 的 `git`、`nix` 运行真实脚本，因此改动这段逻辑无需联网或构建即可验证；该测试与 flake check 一起在 CI 中运行。

上游 `Publish Nix update` 工作流会在稳定版实际发布后，触发本仓库 `main` 分支上的
`Update NyaTerm`。上游仓库需配置 `NIX_UPDATE_TOKEN` secret，授予其对
`nyakang/nix-nyaterm` 的 **Actions: write** 权限。每周一定时任务（北京时间
11:17）和手动 `workflow_dispatch` 继续作为兜底。更新器跟随支持的 major 版本线内
最新稳定版，生成的 PR 仍需 review 后合并。

自 2.1.0 起原生协议 helper 不再属于应用 workspace。上游在独立的 `nyakang/nyaterm-plugins` 仓库中构建并签名这些组件，再以原生组件的形式发布，由应用从自身的「插件」界面下载到用户数据目录。上游自己的 Linux 软件包只包含应用与 MCP，本包保持一致：`nix/package.nix` 不再需要 FFmpeg、Android helper 或 bindgen 构建 hook。这些组件是上游构建的 Linux 二进制；在 NixOS 上若某组件启动失败，通常是动态依赖解析不到，`programs.nix-ld` 是通用解法，本包无法预先替它解决。

引用为 commit 时每周任务并非空转：独立的 `verify-pin` 任务会在两个架构上构建本次运行所属分支的引用，因此 revision 失效或依赖无法编译都会在同一周内让该次运行失败。引用未变动时这只是缓存命中。

有版本更新时，`Update NyaTerm` 会自动开 Pull Request，因此日常只需 review 后 merge。该工作流始终推送到固定分支 `chore/update-nyaterm`，并复用该分支上已有的 Pull Request 而非重复创建，因此未合并的更新只会被刷新，不会堆积多个 PR。由于使用默认 `GITHUB_TOKEN` 创建的 Pull Request 不会触发 `pull_request` 工作流，该工作流会在开 PR 前自行完成双架构构建。构建通过后才会提交或开 PR；若新版本的源码结构不兼容，需要先调整 package 表达式，不能只改 hash。

升级时会更新源码引用、`flake.lock` 和 vendored 依赖的 `cargoHash`。版本号取自上游 workspace `Cargo.toml`，依赖图直接来自上游 `Cargo.lock`，两者都不需要复制进本仓库。有四点需要注意：

- 该引用必须能构建 cargo 的 default members：`crates/nyaterm-app` 产出 `nyaterm`，`nyaterm-mcp` 产出 `nyaterm-mcp`。自 2.1.0 起原生协议 helper 不再属于该 workspace——它们由 `nyakang/nyaterm-plugins` 单独构建、签名并以原生组件形式发布——因此 `nix/package.nix` 不再提供 FFmpeg、Android 或 bindgen 依赖。不再构建这两个默认成员的版本无法打包。
- 自 2.1.2 起，`Cargo.lock` 里若干 crate 指向上游 fork 而非 crates.io，而 `fetchCargoVendor` 所用的 helper 无法查询其中一个 workspace：cargo 会因为某个成员覆盖了继承来的 `default-features` 而拒绝 `gpui-kit`。因此 vendoring 走 `nix/cargo-deps.nix`——它等同 `fetchCargoVendor`，只是把 helper 打了补丁，在 metadata 查询失败时改为直接读取该 crate 的清单。hash 仍然是下载暂存目录的 hash，所以 `scripts/update-upstream.sh` 照旧采纳它。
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
