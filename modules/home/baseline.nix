# At every activation, compares this home with its host's /etc/gamindustri/baseline.json and prints one line per
# difference: another nixpkgs, a baseline older than 30 days, GL/Vulkan programs on an older glibc than the driver.
# It only warns. The host's file is read when the home activates, never while it evaluates. Also puts `gi` on the PATH.
{
  self,
  nixpkgs,
}: {
  lib,
  pkgs,
  ...
}: let
  gi = pkgs.callPackage ../../packages/gi {};
  home = pkgs.writeText "gamindustri-baseline.json" (builtins.toJSON {
    utils = self.rev or "dirty";
    nixpkgs = nixpkgs.rev;
    inherit (nixpkgs) lastModified;
  });
in {
  home.packages = [gi]; # the reminder points at `gi drift`
  home.activation.gamindustriBaseline = lib.hm.dag.entryAfter ["writeBoundary"] ''
    ${gi}/bin/gi baseline compare ${home} "$newGenPath" || true
  '';
}
