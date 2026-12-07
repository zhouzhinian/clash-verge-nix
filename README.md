# clash-verge-nix
![主界面](docs/screenshot.png)

国内爱好者，初次安装可以移步我的另一个仓库：nixos，那个仓库我配置了适合国内网络环境的参数。

[![build-and-cache](https://github.com/zhouzhinian/clash-verge-nix/actions/workflows/cache.yml/badge.svg)](https://github.com/zhouzhinian/clash-verge-nix/actions/workflows/cache.yml)
[![binary cache](https://img.shields.io/badge/cachix-clash--verge--nix-blue)](https://clash-verge-nix.cachix.org)

把 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev) 打包成一个可自行维护的 flake，
附带与 nixpkgs 同源的 `programs.clash-verge` NixOS 模块，并把构建产物推到自己维护的二进制缓存。

| 项目 | 版本 |
| --- | --- |
| clash-verge-rev | **2.5.10** |
| clash-verge-service-ipc | 2.7.7 |
| 核心（mihomo） | 跟随你系统的 nixpkgs |
| 二进制缓存 | `https://clash-verge-nix.cachix.org` |

## 为什么有这个仓库

nixpkgs 里的 `clash-verge-rev` 还停在 **2.5.2**，而
[2.5.2 → 2.5.10 的 PR](https://github.com/NixOS/nixpkgs/pull/567454) 随原维护者退出（[#595497](https://github.com/NixOS/nixpkgs/pull/595497)）一起搁置了。
这个仓库把那份适配工作接过来，自己跟着上游走。

## 快速开始（NixOS，推荐）

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    clash-verge.url = "github:zhouzhinian/clash-verge-nix";
    # 可选：复用你系统的 nixpkgs（store 里少一份依赖闭包），
    # 代价是产物缓存不命中、要自己编。详见下面「二进制缓存」一节。
    clash-verge.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, clash-verge, ... }: {
    nixosConfigurations.you = nixpkgs.lib.nixosSystem {
      modules = [
        ./configuration.nix
        clash-verge.nixosModules.default
        {
          programs.clash-verge = {
            enable = true;
            serviceMode = true;
            tunMode = true;
          };
        }
      ];
    };
  };
}
```

```bash
sudo nixos-rebuild switch --flake /etc/nixos#you
```

模块会做这些事：

- 默认使用本 flake 自己构建的包（`packages.${system}.default`），和 CI 推进缓存的是同一个
  derivation，所以开箱即命中；想换包仍可显式 `programs.clash-verge.package = ...` 覆盖；
- 注册了 overlay，`pkgs.clash-verge-rev` 也指向本仓库的包（跟随你系统的 nixpkgs 构建）；
- `serviceMode` 起 `clash-verge-service.service`，建立 `/run/clash-verge-service` 和共享的执行锁；
- `tunMode` 通过 `security.wrappers` 给二进制加 `cap_net_admin` 等能力，并把
  `networking.firewall.checkReversePath` 默认设为 `"loose"`（有 assertion 守卫）；
- 自动挂上本仓库的 Cachix 缓存（`mkDefault`，可被自己的 `nix.settings` 覆盖）。

## 二进制缓存

CI（[`cache.yml`](.github/workflows/cache.yml)）在每次 push 到 main 时构建 x86_64-linux 的包，
推到 `clash-verge-nix` 这个公开缓存并 `pin` 住最新一版。

### 什么时候会命中

缓存里的产物是 CI 用**本仓库 `flake.lock` 固定的 nixpkgs** 构建的，所以：

| 你的用法 | 编译产物 | 两个 FOD（cargo vendor / pnpm） |
| --- | --- | --- |
| `nix run` / `nix build github:zhouzhinian/clash-verge-nix` | ✅ 命中，直接下载 | ✅ 命中 |
| **模块默认**（`programs.clash-verge.enable = true`） | ✅ 命中，直接下载 | ✅ 命中 |
| 模块 + `clash-verge.inputs.nixpkgs.follows = "nixpkgs"` | ❌ 自己编 | ✅ 命中 |
| 模块 + `programs.clash-verge.package = pkgs.clash-verge-rev` | ❌ 自己编 | ✅ 命中 |

模块默认取的是本 flake 自己（`flake.lock` 里固定的 nixpkgs）构建的包，和 CI 推上去的是
**同一个 derivation**，所以开箱即命中。后两行是你主动换成「跟随系统 nixpkgs」的写法——
省一份 gtk/webkit 依赖闭包，代价是要自己编译。

原因：产物 drv 里带着 nixpkgs 的 stdenv、gtk、webkitgtk，nixpkgs rev 一变 drv 就变；
而 vendor / pnpm 这些固定输出派生（FOD）是按内容寻址的，跨 nixpkgs 版本路径不变。
换句话说——**即使产物没命中，你也能省掉 700 次 crates.io 下载**。

想省闭包就显式换回系统那份（still 2.5.10，只是用你的 nixpkgs 编译）：

```nix
programs.clash-verge.package = pkgs.clash-verge-rev;
```

### 手动挂载（不用模块的人）

```bash
cachix use clash-verge-nix
```

或者手写：

```nix
nix.settings.extra-substituters = [ "https://clash-verge-nix.cachix.org" ];
nix.settings.extra-trusted-public-keys = [
  "clash-verge-nix.cachix.org-1:g+AqiCs2ufjhX/u3EH82Zwxt29ie3k5eWuep/LFN7qc="
];
```

### 自己编要多久

上游 `Cargo.toml` 的 `[profile.release]` 是性能优先配置（`codegen-units = 1`、`lto = "thin"`、
`debug = 1`）。本仓库在 `nix/unwrapped.nix` 里覆盖成了编译友好取值，并关掉了 `doCheck`
（原本 `checkPhase` 要跑一遍 **0 个测试**、耗时 9 分半）：

```nix
env = {
  OPENSSL_NO_VENDOR = 1;
  CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";   # 上游是 1，几乎串行
  CARGO_PROFILE_RELEASE_LTO = "false";
  CARGO_PROFILE_RELEASE_DEBUG = "false";
  CARGO_PROFILE_RELEASE_SPLIT_DEBUGINFO = "off";
};
doCheck = false;
```

实测：

| 配置 | 本机 16 核 | GitHub 4 核 |
| --- | --- | --- |
| 上游原始配置 | 24 分钟 | 42 分钟 |
| 本仓库当前配置 | **5 分 50 秒** | **15 分 41 秒** |

代价：二进制从 54 MB 涨到 75 MB（关掉 LTO 后跨模块优化变少）。想要上游那份运行时性能，
把上面几个 `CARGO_PROFILE_RELEASE_*` 删掉即可——注意改 drv 会让缓存失效。

## 其他用法

```bash
# 直接跑（走缓存，装起来是下载而不是编译）
nix run   github:zhouzhinian/clash-verge-nix
nix build github:zhouzhinian/clash-verge-nix#clash-verge-rev

# 本仓库内
nix build .
```

只想要 overlay，不用模块：

```nix
nixpkgs.overlays = [ inputs.clash-verge.overlays.default ];
```

## 结构

```
flake.nix                 # packages / overlays / nixosModules
nix/package.nix           # 顶层包装：拼装 unwrapped + service + mihomo + geo 数据
nix/unwrapped.nix         # tauri 前端 + rust 后端（pnpm + cargo 双哈希）
nix/service.nix           # clash-verge-service-ipc（service mode 的守护进程）
nix/module.nix            # programs.clash-verge NixOS 模块
nix/patches/              # 对上游源码的补丁（见下）
.github/workflows/cache.yml  # 构建 + 推 Cachix
update.sh                 # 发新版后重新计算哈希的脚本
```

补丁各自解决什么：

| 补丁 | 作用 |
| --- | --- |
| `update-webpki.patch` | 上游 `rustls-webpki` 版本落后，临时对齐；上游升级后应删除 |
| `patch-execution-lock.patch` | 让 client 与 service 共用 `/run/clash-verge-service/core-execution.lock` 做互斥 |
| `patch-packaged-core.patch` | 让 service 使用打包时选定的 `mihomo`，而不是去 `/var/lib` 安装核心 |
| `patch-systemd-runtime-dir.patch` | 把 socket 访问策略交给 systemd `RuntimeDirectory` / `Group` |

## 维护流程（上游发版后）

```bash
./update.sh 2.5.11     # 改版本号 + 自动求 src / pnpm / cargo 三个哈希
```

脚本做的事：把 `version` 换成新值，把三处哈希置成 fake hash，依次 build 并从
`hash mismatch ... got: sha256-...` 里取回真实哈希写回，最后完整 build 一次。

推上去之后 CI 会自动构建新版本并更新缓存，不需要手动 `cachix push`。
仓库需要配置 secret `CACHIX_AUTH_TOKEN`（[app.cachix.org](https://app.cachix.org/personal-auth-tokens)）。

需要人工确认的点：

1. `nix/service.nix` 里 `clash-verge-service-ipc` 的版本（独立仓库，有自己的 release）——
   上游 client 升级后通常要求 service 同步升级。
2. `nix/patches/*.patch` 是否还能 apply；上游改动相关文件时要重新 rebase，
   尤其 `patch-packaged-core.patch` 覆盖 `src/core/installation.rs` 等路径。
3. `update-webpki.patch` 是否已可删除。

## 注意

- 从源码构建（rust + pnpm），首次需要访问 `github.com`、crates.io、npm registry。
  这些是固定输出派生（FOD），会继承 `https_proxy` / `http_proxy`：
  `export HTTPS_PROXY=http://127.0.0.1:7897 HTTP_PROXY=http://127.0.0.1:7897`。
- vendor 那步会并发 5 路下载 700 个 crate，**单次读超时 10 秒**就整体失败（`Read timed out`）。
  国内网络不稳时重跑即可，已完成的 FOD 会复用。
- 若 nix 报 `Read-only file system`（多见于沙箱/CI 环境），把缓存目录指到可写处：
  `export XDG_CACHE_HOME=$PWD/.cache`。
- `tunMode` 通过 `security.wrappers` 给二进制加 `cap_net_admin` 等能力，并要求
  `networking.firewall.checkReversePath = "loose"`（模块里有 assertion，会自动设默认值）。
- 本仓库与 nixpkgs 的 `programs.clash-verge` 模块同源；长期来看把这份适配回馈到
  nixpkgs（把 `meta.maintainers` 换成自己）对所有人更好。

## 来源与致谢

- 包与模块的适配取自 [NixOS/nixpkgs#567454](https://github.com/NixOS/nixpkgs/pull/567454)
  的工作（原始 diff 和改动前的文件留在 `notes/` 里，便于对照与 rebase）。
- 上游：[clash-verge-rev](https://github.com/clash-verge-rev/clash-verge-rev)、
  [clash-verge-service-ipc](https://github.com/clash-verge-rev/clash-verge-service-ipc)。
