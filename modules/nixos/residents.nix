# Every directory in `source` with a valid identity.toml becomes an account. The resident says who it is;
# the host says what every resident gets. Privilege beyond that is granted per group, e.g. users.groups.wheel.members.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.gamindustri.residents;
  found = import ../../lib/residents.nix lib cfg.source;
  uses = shell: lib.any (id: id.shell == shell) (lib.attrValues found.accounts);
in {
  options.gamindustri.residents = {
    source = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "A residents tree, usually a flake = false input.";
    };
    groups = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Groups every resident of this host gets.";
    };
  };

  config = lib.mkIf (cfg.source != null) {
    users.users =
      lib.mapAttrs (_: id: {
        isNormalUser = true;
        inherit (id) description;
        shell = pkgs.${id.shell};
        extraGroups = cfg.groups;
      })
      found.accounts;

    # NixOS requires these for zsh and fish users.
    programs.zsh.enable = lib.mkIf (uses "zsh") (lib.mkDefault true);
    programs.fish.enable = lib.mkIf (uses "fish") (lib.mkDefault true);

    # A bad identity skips that resident. A name that belongs to a system account (root, nobody, a service)
    # stops the host through NixOS's own user assertions.
    warnings = lib.mapAttrsToList (name: why: "resident ${name} skipped: ${why}") found.problems;

    # A skipped resident this host grants a group to (its admin, say) stops the host instead of vanishing.
    assertions = map (name: {
      assertion = !(found.problems ? ${name});
      message = "resident ${name} is skipped (${found.problems.${name}}), but this host grants it a group";
    }) (lib.unique (lib.concatMap (g: g.members) (lib.attrValues config.users.groups)));
  };
}
