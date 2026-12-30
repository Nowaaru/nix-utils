# The shared commands (`gi drift`, `gi baseline ...`, the gates); see gi.py.
{
  python3,
  writeScriptBin,
}:
writeScriptBin "gi" "#!${python3.interpreter}\n${builtins.readFile ./gi.py}"
