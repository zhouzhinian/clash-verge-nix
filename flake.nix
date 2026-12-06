{
  description = "Clash Verge Rev, packaged and maintained as a flake";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      eachSystem = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = eachSystem (pkgs: rec {
        clash-verge-rev = pkgs.callPackage ./nix/package.nix { };
        default = clash-verge-rev;
      });

      overlays.default = _final: prev: {
        clash-verge-rev = prev.callPackage ./nix/package.nix { };
      };

      # Drop-in replacement for nixpkgs' `programs.clash-verge` module.
      # 默认用本 flake 固定 nixpkgs 构建的包（packages.${system}.default）：
      # 它和 CI 推进缓存的产物是同一个 derivation，用模块的系统因此能直接下载。
      # 想跟随系统自己的 nixpkgs（省一份依赖闭包，但缓存不命中）就覆盖回去：
      #   programs.clash-verge.package = pkgs.clash-verge-rev;
      nixosModules.default =
        { pkgs, lib, ... }:
        {
          imports = [ ./nix/module.nix ];
          nixpkgs.overlays = [ self.overlays.default ];
          programs.clash-verge.package =
            lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };

      nixosModules.clash-verge = self.nixosModules.default;
    };
}
