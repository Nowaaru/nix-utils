# Repository tooling for participants (REVAMP Phase 1). In a flake-parts flake:
#
#   imports = [ inputs.gamindustri-utils.flakeModules.dev ];
#
#   nix fmt            formats every tracked .nix file with alejandra, the editor's formatter
#   nix flake check    fails on unformatted .nix files or on secrets (gitleaks)
#   nix run .#lint     deadnix and statix; report only until Phase 2 removes the dead code
#
# It brings its own nixpkgs, so the importing flake needs no nixpkgs input.
# The pre-commit hook lives in each repository (.githooks/) and never evaluates the flake.
{inputs}: {self, ...}: {
  perSystem = {system, ...}: let
    pkgs = inputs.nixpkgs.legacyPackages.${system};
  in {
    formatter = pkgs.writeShellApplication {
      name = "gamindustri-fmt";
      runtimeInputs = [pkgs.alejandra pkgs.git];
      text = ''
        if [ "$#" -gt 0 ]; then exec alejandra --quiet "$@"; fi
        git ls-files -z -- '*.nix' | xargs -0 -r alejandra --quiet
      '';
    };

    checks = {
      format = pkgs.runCommandLocal "gamindustri-format-check" {nativeBuildInputs = [pkgs.alejandra];} ''
        alejandra --check --quiet ${self}
        touch "$out"
      '';
      secrets = pkgs.runCommandLocal "gamindustri-secrets-check" {nativeBuildInputs = [pkgs.gitleaks];} ''
        gitleaks dir ${self} --redact --no-banner
        touch "$out"
      '';
    };

    apps.lint = {
      type = "app";
      program = pkgs.lib.getExe (pkgs.writeShellApplication {
        name = "gamindustri-lint";
        runtimeInputs = [pkgs.deadnix pkgs.statix pkgs.git];
        text = ''
          status=0
          git ls-files -z -- '*.nix' | xargs -0 -r deadnix --fail || status=1
          statix check . || status=1
          exit "$status"
        '';
      });
    };
  };
}
