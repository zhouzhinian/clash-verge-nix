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

      # Drop-in replacement for nixpkgs' `programs.clash-verge` module:
      # the overlay makes `pkgs.clash-verge-rev` resolve to this flake's
      # package, so the module's `package` default follows along.
      nixosModules.default = _: {
        imports = [ ./nix/module.nix ];
        nixpkgs.overlays = [ self.overlays.default ];
      };

      nixosModules.clash-verge = self.nixosModules.default;
    };
}
