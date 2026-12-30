# The surface kept for flakes outside the federation that use nix-utils directly or through another flake's lock
# (REVAMP 3.7): legacyPackages.<system>.{default,master} and lib.singleton, both kept in flake.nix, and
# pkgs.lib.gamindustri.withInputs, kept here exactly as it was. Remove once nothing uses it (Phase 9).
{
  attrsets,
  asserts,
  lists,
  ...
}: {
  gamindustri = {
    withInputs = this: with_inputs: let
      imported =
        if (builtins.elem (builtins.typeOf this) ["path" "string"])
        then import this
        else this;
      is_attrset = builtins.isAttrs imported;
      parameters = builtins.functionArgs imported;
      unfillableParameters = builtins.attrNames (attrsets.filterAttrs (_k: v: !v && this ? k)) parameters;
      amtUnfillable = builtins.length unfillableParameters;
    in
      if is_attrset
      then imported
      else
        (
          if
            (asserts.assertMsg (builtins.isFunction imported
              || (asserts.assertMsg (
                  amtUnfillable
                  == 0
                ) "parameters ${lists.imap0 (k: v: "${
                    if (k - 1 == amtUnfillable)
                    then "'${v},' and"
                    else
                      (
                        if (k == amtUnfillable)
                        then "'${v}'"
                        else "'${v}',"
                      )
                  }")
                  unfillableParameters} do not have defaults and are not filled in by parameter 'args'") {})
            "input function is not of type function (got ${builtins.typeOf this})")
          then (import this (attrsets.filterAttrs (k: _: (builtins.elem k (builtins.attrNames parameters))) with_inputs))
          else {}
        );
  };
}
