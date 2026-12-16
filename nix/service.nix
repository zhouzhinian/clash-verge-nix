{
  lib,
  rustPlatform,
  fetchFromGitHub,
  meta,
  mihomo,
  procps,
  replaceVars,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "clash-verge-service-ipc";
  version = "2.8.2";

  src = fetchFromGitHub {
    owner = "clash-verge-rev";
    repo = "clash-verge-service-ipc";
    tag = "v${finalAttrs.version}";
    hash = "sha256-lWMwjRV0MbkcHgmoSVtBfzDldVJ50ClvSUfu9G8HeRg=";
  };

  patches = [
    ./patches/patch-execution-lock.patch
    # Use the mihomo selected at package build time instead of the core copy
    # that upstream expects a privileged installer to stage under /var/lib.
    (replaceVars ./patches/patch-packaged-core.patch {
      mihomo = lib.getExe mihomo;
    })
    # Let systemd's RuntimeDirectory and Group own the IPC socket access policy.
    ./patches/patch-systemd-runtime-dir.patch
  ];

  cargoHash = "sha256-37TvoT/Dko5D6ol+5bB4dtTkpzn43zZR9P9BcGAdI3A=";

  buildFeatures = [
    "standalone"
  ];

  # 2.8.2 新增的集成测试需要真实的多用户环境（chown 成其它 uid）和
  # 预先存在的 /run/clash-verge-service 目录，这两者在 Nix 构建沙箱里都不存在，
  # 因此跳过 checkPhase（编译已在 build 阶段验证）。
  doCheck = false;

  nativeCheckInputs = [
    procps
  ];
  # build test helper binaries for tests
  preCheck = ''
    cargo build --features=standalone,test
  '';
  checkFeatures = [
    "standalone"
    "test"
    "client"
  ];
  inherit meta;
})
