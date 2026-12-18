# REVAMP Appendix B and C as commands:
#   gi-drift OLD.drv NEW.drv          the leaves where two derivation graphs first differ
#   gi-gl-check GENERATION GLIBC      paths that link GL/Vulkan against a glibc older than the driver's
{
  python3,
  symlinkJoin,
  writeScriptBin,
}: let
  script = name: file: writeScriptBin name "#!${python3.interpreter}\n${builtins.readFile file}";
in
  symlinkJoin {
    name = "gi";
    paths = [
      (script "gi-drift" ./drv-drift.py)
      (script "gi-gl-check" ./gl-check.py)
    ];
  }
