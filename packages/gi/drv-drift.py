#!/usr/bin/env python3
# drv-drift OLD.drv NEW.drv — report the leaves where two derivation graphs diverge
import re, subprocess, sys

def refs(p):
    return subprocess.check_output(["nix-store", "-q", "--references", p], text=True).split()

def name(p):
    return re.sub(r"^/nix/store/[a-z0-9]{32}-", "", p)

seen = set()

def walk(a, b, depth=0):
    if a == b or (a, b) in seen or depth > 9:
        return
    seen.add((a, b))
    ra, rb = set(refs(a)), set(refs(b))
    old = {name(x): x for x in ra - rb}
    new = {name(x): x for x in rb - ra}
    both = [k for k in old if k in new and k.endswith(".drv")]
    gone, added = sorted(set(old) - set(new)), sorted(set(new) - set(old))
    if not both or gone or added:
        src = [k for k in old if not k.endswith(".drv")]
        print("  " * depth + name(a), "| removed", gone[:6], "| added", added[:6],
              "" if both else f"<- LEAF, changed inputs: {src[:5]}")
    for k in both:
        walk(old[k], new[k], depth + 1)

walk(sys.argv[1], sys.argv[2])
