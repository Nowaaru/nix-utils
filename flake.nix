{
  description = "Description for the project";

  inputs = {
    # drift: the `master` package set, for packages the baseline does not have yet
    nixpkgs-master.url = "github:nixos/nixpkgs/master";
    # drift: the `stable` package set (the current release)
    nixpkgs-mirror.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable"; # 3016b4b15d13f3089db8a41ef937b13a9e33a8df
    nurpkgs = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    flake-utils.url = "github:numtide/flake-utils";

    nix-colors.url = "github:misterio77/nix-colors";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ {
    flake-parts,
    home-manager,
    nixpkgs,
    ...
  }:
    flake-parts.lib.mkFlake {inherit inputs;} ({
      self,
      withSystem,
      flake-parts-lib,
      ...
    }: let
      # nixpkgs' own lib, so pkgs.lib, nixosSystem and the version label agree on one revision.
      lib = nixpkgs.lib.extend (_prev: final: let
        overrides =
          {
            flake-parts = flake-parts-lib;
            maintainers = [];
            teams = [];
            inherit withSystem;
          }
          // home-manager.lib;
      in
        overrides // import ./compat.nix final);
    in rec {
      imports = [
        inputs.home-manager.flakeModules.home-manager
      ];

      systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];

      perSystem = {
        self',
        inputs',
        pkgs,
        system,
        ...
      }: let
        config = {
          allowUnfree = true;
          rocmSupport = true;
          permittedInsecurePackages = [
            "dotnet-sdk-6.0.428"
            "dotnet-sdk-7.0.410"
            "dotnet-runtime-7.0.20"
          ];

          nvidia.acceptLicense = true;
        };
      in rec {
        _module.args.pkgs = legacyPackages.default;

        devShells.default = legacyPackages.default.mkShell {
          packages = [pkgs.nushell];
          shellHook = ''
            nu -li
          '';
        };

        legacyPackages = let
          default = overlayLib inputs.nixpkgs;
          overlayLib = nixpkgs-item: let
            imported = import nixpkgs-item {
              inherit system config;
            };
          in
            imported.extend (_s: p: {
              lib = imported.lib.extend (_super: _prev:
                (lib.removeAttrs lib ["teams" "licenses" "maintainers"])
                // {
                  inherit (nixpkgs-item.lib) nixosSystem;
                  inherit (p.lib) teams maintainers licenses;
                  inherit (inputs.nixpkgs-master.lib) importService services; # ok i guess
                });
            });
        in {
          inherit default;
          unstable = default;
          stable = overlayLib inputs.nixpkgs-mirror;
          master = overlayLib inputs.nixpkgs-master;

          nur = import inputs.nurpkgs {
            pkgs = self'.legacyPackages.default;
            nurpkgs = import inputs.nixpkgs {
              inherit system config;
            };
          };
        };

        packages.gi = inputs'.nixpkgs.legacyPackages.callPackage ./packages/gi {};
      };

      flake = {
        lib = lib // {readResidents = import ./lib/residents.nix inputs.nixpkgs.lib;};
        nixosModules = {
          residents = ./modules/nixos/residents.nix;
          baseline = flake-parts-lib.importApply ./modules/nixos/baseline.nix {
            inherit self;
            inherit (inputs) nixpkgs;
          };
        };
        homeModules.baseline = flake-parts-lib.importApply ./modules/home/baseline.nix {
          inherit self;
          inherit (inputs) nixpkgs;
        };
        flakeModules.dev = flake-parts-lib.importApply ./modules/flake/dev.nix {inherit inputs;};
      };
    });
}
