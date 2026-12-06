# clash-verge-nix

本人是NixOS爱好者，这个flake纯粹是DEEPSEEK HARNESS自己做的。

把 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev) 打包成一个可自行维护的 flake，附带与 nixpkgs 一致的 `programs.clash-verge` NixOS 模块。

存在的理由：nixpkgs 里的 `clash-verge-rev` 还停在 **2.5.2**，而
[2.5.2 → 2.5.10 的 PR](https://github.com/NixOS/nixpkgs/pull/567454) 随原维护者退出（[#595497](https://github.com/NixOS/nixpkgs/pull/595497)）一起搁置了。这个仓库把那份适配工作接过来，跟着上游走。

当前版本：**2.5.10**（service: `clash-verge-service-ipc` 2.7.7）

## 用法

### 直接跑 / 构建

```bash
nix run   github:zhouzhinian/clash-verge-nix
nix build github:zhouzhinian/clash-verge-nix#clash-verge-rev
# 本仓库内：
nix build .
```

### 作为你系统 flake 的输入（推荐）

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    clash-verge.url = "github:zhouzhinian/clash-verge-nix";
    # 关键：让本 flake 用你系统的 nixpkgs，避免第二份 nixpkgs/重复闭包
    clash-verge.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, clash-verge, ... }: {
    nixosConfigurations.you = nixpkgs.lib.nixosSystem {
      modules = [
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

`nixosModules.default` 会注册一个 overlay，使 `pkgs.clash-verge-rev` 指向本仓库的包，
所以模块原有的 `package` 默认值自动生效；想换包时仍可显式 `package = ...` 覆盖。

### overlay 单独用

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

需要人工确认的点：

1. `nix/service.nix` 里 `clash-verge-service-ipc` 的版本（独立仓库，有自己的 release）——
   上游 client 升级后通常要求 service 同步升级。
2. `nix/patches/*.patch` 是否还能 apply；上游改动相关文件时要重新 rebase，
   尤其 `patch-packaged-core.patch` 覆盖 `src/core/installation.rs` 等路径。
3. `update-webpki.patch` 是否已可删除。

## 注意

- 从源码构建（rust + pnpm），首次 build 需要访问 `github.com`、crates.io、npm registry。
  这些是固定输出派生（FOD），会继承 `https_proxy` / `http_proxy`，所以先修好代理再跑：

  ```bash
  export HTTPS_PROXY=http://127.0.0.1:7897 HTTP_PROXY=http://127.0.0.1:7897
  nix build .
  ```

  产物约几百 MB，编译时间按机器性能 10–40 分钟。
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

