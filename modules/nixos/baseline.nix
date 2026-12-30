# Writes /etc/gamindustri/baseline.json: what this host runs, so a resident's home can compare at switch time (REVAMP §6).
{
  self,
  nixpkgs,
}: {
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.hardware.graphics.enable {
    environment.etc."gamindustri/baseline.json".text = builtins.toJSON {
      utils = self.rev or "dirty";
      nixpkgs = nixpkgs.rev;
      inherit (nixpkgs) lastModified;
      mesa = config.hardware.graphics.package.version;
      glibc = config.hardware.graphics.package.stdenv.cc.libc.version;
    };
  };
}
