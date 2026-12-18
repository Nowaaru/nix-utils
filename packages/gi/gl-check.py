#!/usr/bin/env python3
# gl-check GENERATION DRIVER_GLIBC: paths that link GL/Vulkan against a glibc older than the driver's
import json, re, subprocess, sys

gen, want = sys.argv[1], tuple(map(int, sys.argv[2].split(".")))
raw = json.loads(subprocess.check_output(["nix", "path-info", "-r", "--json", gen]))
items = raw.items() if isinstance(raw, dict) else ((i["path"], i) for i in raw)
name = lambda p: p.rsplit("/", 1)[-1][33:]
bad = []
for path, info in items:
    refs = [name(r) for r in info["references"]]
    if not any(re.match(r"(libglvnd|vulkan-loader|libgbm)-", r) for r in refs):
        continue
    found = [tuple(map(int, m.groups())) for r in refs if (m := re.match(r"glibc-(\d+)\.(\d+)-\d+$", r))]
    if found and min(found) < want:
        bad.append((min(found), name(path)))
for v, n in sorted(bad):
    print(f"{v[0]}.{v[1]}  {n}")
print(f"{len(bad)} older than {sys.argv[2]}")
