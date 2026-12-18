{
  description = "Description for the project";

  inputs = {
    nixpkgs-master.url = "github:nixos/nixpkgs/master";
    nixpkgs-mirror.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-lib.url = "github:nix-community/nixpkgs.lib";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable"; # 3016b4b15d13f3089db8a41ef937b13a9e33a8df
    nurpkgs = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs-lib";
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
    nixpkgs-lib,
    ...
  }:
    flake-parts.lib.mkFlake {inherit inputs;} (flake-params @ {
      config,
      withSystem,
      flake-parts-lib,
      ...
    }: let
      lib = nixpkgs-lib.outputs.lib.extend (prev: final: let
        overrides =
          {
            flake-parts = flake-parts-lib;
            maintainers = [];
            teams = [];
            inherit withSystem;
          }
          // home-manager.lib;
        gamindustri = prev.callPackageWith (final // overrides) ./lib {
          inherit inputs flake-parts-lib;
          flake = config.flake;
          self = ./.;
          lib = final // overrides;
        };
      in
        overrides // {inherit gamindustri;});
    in rec {
      imports = [
        inputs.home-manager.flakeModules.home-manager
      ];

      systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];

      perSystem = {
        config,
        self',
        inputs',
        final,
        pkgs,
        system,
        ...
      } @ systemArguments: let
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

        # overlayAttrs = lib.foldlAttrs (acc: k: v: acc // { ${lib.strings.removeSuffix ".nix" k} = import builtins.readDir ./overlays);

        legacyPackages = let
          overlayLib = nixpkgs-item: let
            imported = import nixpkgs-item {
              inherit system config;
                  
            };
          in
            imported.extend (s: p: {
              lib = imported.lib.extend (super: prev:
                (lib.removeAttrs lib ["teams" "licenses" "maintainers"])
                // {
                  inherit (nixpkgs-item.lib) nixosSystem;
                  inherit (p.lib) teams maintainers licenses;
                  inherit (inputs.nixpkgs-master.lib) importService services; # ok i guess
                });
            });
        in {
          default = overlayLib inputs.nixpkgs;
          unstable = overlayLib inputs.nixpkgs;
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

        packages.floorp-binary = 
        let 
          unw = {
            unwrapped = legacyPackages.master.floorp-bin-unwrapped.overrideAttrs {
              src = legacyPackages.master.fetchurl {
                  # url = "https://github.com/Floorp-Projects/Floorp/releases/download/v12.7.0/floorp-linux-x86_64.tar.xz";
                  url = "https://github.com/Floorp-Projects/Floorp/releases/download/v12.21.1/floorp-linux-x86_64.tar.xz";
                  hash = "sha256-fc7cv+90eBkVOwucVBqcH09JZbByDxbV0jfTmwww1hM=";
              };
            }; 
          }; 
        in
          legacyPackages.master.wrapFirefox unw.unwrapped {
          };
        # (legacyPackages.master.floorp-bin.overrideAttrs {
        #     inherit (unw) unwrapped;
        #     ligma-balls = true;
        # });

        # Per-system attributes can be defined here. The self' and inputs'
        # module parameters provide easy access to attributes of the same
        # system.

        # Equivalent to  inputs'.nixpkgs.legacyPackages.hello;
      };

      flake = let
        overlays = let
          mkOverlay = outputFunction: _: prev: (withSystem prev.stdenv.hostPlatform.system outputFunction);
        in {
          # The usual flake attributes can be defined here, including system-
          # agnostic ones like nixosModule and system-enumerating ones, although
          # those are more easily expressed in perSystem.
          extend-lib = mkOverlay (overlayParams @ {config, ...}: {
            inherit lib;
          });

          node-neovim = mkOverlay (overlayParams @ {config, ...}: {
            nodePackages = config.legacyPackages.default.nodePackages // {neovim = config.packages.master.node-neovim-client;}; # config.legacyPackages.nodePackages // { neovim = final.neovim-node-client; };
          });

          stable-basedpyright = mkOverlay (overlayParams @ {config, ...}: {
            inherit
              (config.legacyPackages.stable)
              basedpyright
              lldb
              ;
          });

          wine-update-10-2 = let
            version = "10.2";
          in
            mkOverlay (overlayParams @ {config, ...}: {
              wineWowPackages.full = config.legacyPackages.wineWowPackages.full.overrideAttrs (a:
                a
                // {
                  inherit version;
                  src = builtins.fetchurl {
                    url = "https://dl.winehq.org/wine/source/10.x/wine-${version}.tar.xz"; #
                    sha256 = "sha256:0gr40jnv4wz23cgvk21axb9k0irbf5kh17vqnjki1f0hryvdz44x";
                  };
                });
            });
        };
      in {
        inherit overlays lib;
        homeManagerModules = {
          plasma = import ./home-modules/plasma;
        };
        flakeModules.dev = flake-parts-lib.importApply ./modules/flake/dev.nix {inherit inputs;};
      };
    });
}
