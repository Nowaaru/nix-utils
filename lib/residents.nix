# Reads a residents tree: every directory that has an identity.toml. Data only; no resident code runs.
# Returns { accounts = { <name> = identity; }; problems = { <name> = "why it is skipped"; }; }
# Exported as lib.readResidents; lib/default.nix skips this file.
lib: source: let
  shells = ["bash" "fish" "nushell" "zsh"];
  problem = name: id: let
    unknown = lib.subtractLists ["description" "shell"] (builtins.attrNames id);
    description = id.description or null;
  in
    if builtins.match "[a-z_][a-z0-9_-]{0,31}" name == null
    then "not a valid user name"
    else if unknown != []
    then "unknown keys: ${toString unknown}"
    else if !(builtins.isString description) || lib.hasInfix ":" description || lib.hasInfix "\n" description
    then "description must be one line of text without ':'"
    else if !(lib.elem (id.shell or null) shells)
    then "shell must be one of: ${toString shells}"
    else null;
  found =
    lib.filterAttrs (name: type: type == "directory" && builtins.pathExists "${source}/${name}/identity.toml")
    (builtins.readDir source);
  identities = lib.mapAttrs (name: _: lib.importTOML "${source}/${name}/identity.toml") found;
  why = lib.mapAttrs problem identities;
in {
  accounts = lib.filterAttrs (name: _: why.${name} == null) identities;
  problems = lib.filterAttrs (_: w: w != null) why;
}
