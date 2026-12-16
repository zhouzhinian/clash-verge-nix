{
  lib,
  mihomo,
  rustPackages_1_100,
  callPackage,
  fetchFromGitHub,
  dbip-asn-lite,
  dbip-country-lite,
  stdenv,
  wrapGAppsHook3,
  v2ray-geoip,
  v2ray-rules-dat,
  libsoup_3,
}:
let
  pname = "clash-verge-rev";
  # Keep service version in sync with upstream's service release.
  version = "2.6.0";

  src = fetchFromGitHub {
    owner = "clash-verge-rev";
    repo = "clash-verge-rev";
    tag = "v${version}";
    hash = "sha256-1mSNH4RTxqrl8wBma1CXFsmXMcz2YpdKKdIFmktUfaM=";
  };

  cargoPatches = [
    # TODO: drop once upstream ships fixed webpki releases
    #  rustls-webpki 0.103.15 -> 0.103.16
    #  webpki-root-certs 1.0.9 -> 1.0.12
    ./patches/update-webpki.patch

    # v2.6.0 上游 Cargo.toml 带了一个仅 macOS perf-harness 用的
    # [patch.crates-io] git 依赖（tauri-plugin-wdio-webdriver），它在 Linux
    # 上不会被 vendored（Cargo.lock 记为 [[patch.unused]]），会让 cargo-tauri
    # 在 offline 模式下重新解析依赖时失败。这里只删掉 Cargo.toml 的 patch 段；
    # Cargo.lock 里对应的 [[patch.unused]] 条目 cargo 会在构建时自行丢弃。
    ./patches/drop-unused-wdio-patch.patch
  ];

  # `pnpm-lock.yaml` dependency tree / `Cargo.lock` vendor tree.
  # Regenerate with ../update.sh after bumping `version`.
  pnpm-hash = "sha256-PJIkMOJ2M0XGiFfxM67+QYpIoLcv6hoYvvbblT8x0jw=";
  vendor-hash = "sha256-LrySoWPX1XBRM/6wuULaz11VWcKvycbeNZcuwsO20fs=";

  service = callPackage ./service.nix {
    inherit
      meta
      mihomo
      ;
  };

  unwrapped = callPackage ./unwrapped.nix {
    # v2.6.0 requires Rust 1.100, while the pinned nixpkgs default rustc is 1.99.1.
    rustPlatform = rustPackages_1_100.rustPlatform;
    inherit
      pname
      version
      src
      cargoPatches
      pnpm-hash
      vendor-hash
      meta
      libsoup_3
      ;
  };

  meta = {
    description = "Clash GUI based on tauri";
    homepage = "https://github.com/clash-verge-rev/clash-verge-rev";
    longDescription = ''
      Clash GUI based on tauri.
      Use `programs.clash-verge.enable = true` (module shipped by this flake)
      to get service mode and TUN capabilities set up declaratively.
    '';
    license = lib.licenses.gpl3Only;
    mainProgram = "clash-verge";
    maintainers = [
      {
        name = "zhouzhinian";
        github = "zhouzhinian";
        # githubId = ...; # 只在提交到 nixpkgs 的 maintainer-list.nix 时才需要
      }
    ];
    platforms = lib.platforms.linux;
  };
in
stdenv.mkDerivation {
  inherit
    pname
    src
    version
    meta
    ;

  nativeBuildInputs = [
    wrapGAppsHook3
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/{bin,share,lib/Clash\ Verge/resources}
    cp -r ${unwrapped}/share/* $out/share
    cp -r ${unwrapped}/bin/clash-verge $out/bin/clash-verge
    ln -s ${service}/bin/clash-verge-service $out/bin/clash-verge-service
    ln -s ${lib.getExe mihomo} $out/bin/verge-mihomo
    ln -s ${v2ray-geoip}/share/v2ray/geoip.dat $out/lib/Clash\ Verge/resources/geoip.dat
    ln -s ${v2ray-rules-dat}/share/v2ray/geosite.dat $out/lib/Clash\ Verge/resources/geosite.dat
    ln -s ${dbip-asn-lite.mmdb} $out/lib/Clash\ Verge/resources/ASN.mmdb
    ln -s ${dbip-country-lite.mmdb} $out/lib/Clash\ Verge/resources/Country.mmdb

    runHook postInstall
  '';

  passthru = {
    inherit unwrapped service;
  };
}
