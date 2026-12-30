#!/usr/bin/env python3
"""gi: the commands every participant shares.

  gi drift [FLAKE...]               each participant's baseline, its age, and every other nixpkgs its lock holds
  gi baseline check [FLAKE...]      build every participant against utils' `next`; writes no locks
  gi baseline promote [FLAKE...]    baseline := next (fast-forward only, local branch)
  gi baseline compare HOME [GEN]    a home against /etc/gamindustri/baseline.json (at activation; warns only)
  gi drv-diff OLD.drv NEW.drv       the leaves where two derivation graphs first differ
  gi gl-check GEN GLIBC             paths in GEN that link GL/Vulkan against a glibc older than GLIBC

FLAKE is a participant's directory: a flake whose lock has a `gamindustri-utils` input.
Without arguments, gi reads $GI_PARTICIPANTS (separated by spaces), else the current directory.

A participant explains a nixpkgs that does not follow the baseline with a comment above the
input that brings it in, in the flake that declares that input:

    # drift: own nixpkgs, keyed to its binary cache
    some-input.url = "...";
"""
import json, os, re, subprocess, sys, tempfile, time

UTILS = "gamindustri-utils"
CANDIDATE = "next"
HOST_BASELINE = "/etc/gamindustri/baseline.json"
REMIND_DAYS = 30
NIX = ["nix", "--extra-experimental-features", "nix-command flakes"]


def run(*cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def days(since):
    return int((time.time() - since) // 86400)


def short(rev):
    return (rev or "?")[:7]


# --- locks -------------------------------------------------------------------------------------

def participants(args):
    return args or os.environ.get("GI_PARTICIPANTS", "").split() or ["."]


def load_lock(flake):
    with open(os.path.join(flake, "flake.lock")) as f:
        lock = json.load(f)
    return lock["nodes"], lock["root"]


def utils_node(nodes, root):
    name = nodes[root].get("inputs", {}).get(UTILS)
    if not isinstance(name, str):
        sys.exit(f"gi: no `{UTILS}` input in this lock")
    return nodes[name]


def git_repo(node):
    """The local repository of a git+file input, or None."""
    locked = node.get("locked", {})
    if locked.get("type") == "git" and locked.get("url", "").startswith("file://"):
        return locked["url"][len("file://"):]
    return None


def utils_repo(flakes):
    repos = {git_repo(utils_node(*load_lock(f))) for f in flakes}
    if len(repos) != 1 or None in repos:
        sys.exit(f"gi: the participants do not lock one local utils repository: {sorted(map(str, repos))}")
    return repos.pop()


def nixpkgs_kind(node):
    locked = node.get("locked", {})
    repo, url = locked.get("repo", "").lower(), locked.get("url", "")
    if repo == "nixpkgs.lib":
        return "lib"
    if repo == "nixpkgs" or "nixexprs" in url or "/nixpkgs" in url:
        return "pkgs"
    return None


def flake_source(node, parent_dir):
    """(flake.nix text, directory) of an input that is on this machine; (None, None) otherwise."""
    locked = node.get("locked", {})
    if locked.get("type") == "path":
        path = locked["path"]
        if not os.path.isabs(path):
            if parent_dir is None:
                return None, None
            path = os.path.join(parent_dir, path)
        try:
            with open(os.path.join(path, "flake.nix")) as f:
                return f.read(), path
        except OSError:
            return None, None
    repo = git_repo(node)
    if repo:
        shown = run("git", "-C", repo, "show", f"{locked['rev']}:flake.nix")
        if shown.returncode == 0:
            return shown.stdout, None
    return None, None


def drift_reason(text, name):
    """The `# drift:` comment directly above input `name`'s declaration, or None."""
    if not text:
        return None
    lines = text.splitlines()
    start = next((i for i, l in enumerate(lines) if re.match(r"\s*inputs\s*=\s*\{", l)), 0)
    declared = re.compile(rf'\s*(inputs\.)?"?{re.escape(name)}"?(\.url)?\s*=')
    for i in range(start, len(lines)):
        if declared.match(lines[i]):
            for line in reversed(lines[:i]):
                if not line.strip().startswith("#"):
                    return None
                if m := re.match(r"\s*#\s*drift:\s*(.+)", line):
                    return m.group(1).strip()
            return None
    return None


def walk(nodes, name, path, source, reason, out):
    """Every node reached by a real (non-follows) edge: (node name, input path, first drift reason on the way)."""
    text, directory = source
    for inp, target in nodes[name].get("inputs", {}).items():
        if not isinstance(target, str):
            continue  # follows: the node is reached through its own path
        why = reason or drift_reason(text, inp)
        out.append((target, path + [inp], why))
        walk(nodes, target, path + [inp], flake_source(nodes[target], directory), why, out)
    return out


def drift(flakes):
    unaccounted = 0
    for flake in flakes:
        nodes, root = load_lock(flake)
        utils = utils_node(nodes, root)
        repo, rev = git_repo(utils), utils["locked"].get("rev")
        ref = utils.get("original", {}).get("ref", "HEAD")
        position = "not a local repository"
        if repo:
            counted = run("git", "-C", repo, "rev-list", "--left-right", "--count", f"{ref}...{rev}")
            if counted.returncode:
                position = f"not in {repo}"
            else:
                behind, ahead = map(int, counted.stdout.split())
                position = ", ".join(filter(None, [f"{behind} behind" if behind else "",
                                                   f"{ahead} ahead" if ahead else ""])) or "up to date"
        base_name = utils.get("inputs", {}).get("nixpkgs")
        base = nodes[base_name]["locked"] if isinstance(base_name, str) else {}
        age = days(base.get("lastModified", time.time()))
        print(f"{flake}\n  {UTILS} {short(rev)} on {ref}, {position}")
        print(f"  nixpkgs {short(base.get('rev'))}, {age} days old"
              + (f" (older than {REMIND_DAYS} days: bump through {CANDIDATE})" if age > REMIND_DAYS else ""))
        with open(os.path.join(flake, "flake.nix")) as f:
            source = (f.read(), flake)
        rows = []
        for name, path, why in walk(nodes, root, [], source, None, []):
            kind = nixpkgs_kind(nodes[name])
            locked = nodes[name].get("locked", {})
            if not kind or name == base_name:
                continue
            if kind == "lib":
                note = "lib only"
            elif locked.get("rev") == base.get("rev"):
                note = "same revision as the baseline"
            elif why:
                note = why
            else:
                unaccounted += 1
                note = 'UNACCOUNTED: follow the baseline, or "# drift: <why>" above the input that brings it in'
            age = f"{days(locked['lastModified'])}d" if "lastModified" in locked else ""
            rows.append(("/".join(path), short(locked.get("rev")), age, note))
        width = max((len(r[0]) for r in rows), default=0)
        for path, rev, age, note in rows:
            print(f"  {path:{width}}  {rev:7}  {age:>5}  {note}")
    return 1 if unaccounted else 0


# --- baseline ----------------------------------------------------------------------------------

def lock_at(repo, commit):
    shown = run("git", "-C", repo, "show", f"{commit}:flake.lock")
    if shown.returncode:
        sys.exit(f"gi: {repo} has no flake.lock at {commit}")
    lock = json.loads(shown.stdout)
    nodes = lock["nodes"]
    return nodes[nodes[lock["root"]]["inputs"]["nixpkgs"]]["locked"]


def check(flakes):
    repo = utils_repo(flakes)
    revs = {b: run("git", "-C", repo, "rev-parse", b).stdout.strip() for b in ("baseline", CANDIDATE)}
    old, new = lock_at(repo, "baseline"), lock_at(repo, CANDIDATE)
    gap = (new["lastModified"] - old["lastModified"]) // 86400
    print(f"candidate {CANDIDATE} {short(revs[CANDIDATE])} (baseline {short(revs['baseline'])}): "
          f"nixpkgs {short(old['rev'])} -> {short(new['rev'])}, {gap} days newer")
    failed = []
    with tempfile.TemporaryDirectory(prefix="gi-check-") as scratch:
        for i, flake in enumerate(flakes):
            # --override-input alone keeps utils' inputs from the participant's old lock; a candidate lock written
            # by `nix flake update` takes them from next, as a real re-pin would. It also re-pins local path inputs
            # (a registry's residents), so they are checked as they are now. The participant's lock is untouched.
            nodes, root = load_lock(flake)
            local = [n for n, t in nodes[root].get("inputs", {}).items()
                     if isinstance(t, str) and nodes[t].get("locked", {}).get("type") == "path"]
            lock = os.path.join(scratch, f"{i}.lock")
            relock = run(*NIX, "flake", "update", UTILS, *local, "--flake", flake, "--override-input", UTILS,
                         f"git+file://{repo}?ref={CANDIDATE}", "--output-lock-file", lock)
            if relock.returncode:
                sys.stderr.write(relock.stderr)
                failed.append(flake)
                continue
            with open(lock) as f:
                written = json.load(f)
            nodes = written["nodes"]
            base = utils_node(nodes, written["root"]).get("inputs", {}).get("nixpkgs")
            got = nodes[base]["locked"].get("rev") if isinstance(base, str) else None
            if got != new["rev"]:
                print(f"gi: {flake}'s candidate lock has nixpkgs {short(got)}, not {CANDIDATE}'s {short(new['rev'])}")
                failed.append(flake)
                continue
            candidate = ["--reference-lock-file", lock, "--no-write-lock-file"]
            targets = []
            for attr, output in (("nixosConfigurations", "config.system.build.toplevel"),
                                 ("homeConfigurations", "activationPackage")):
                names = run(*NIX, "eval", "--json", f"{flake}#{attr}", "--apply", "builtins.attrNames", *candidate)
                if names.returncode == 0:
                    targets += [f"{flake}#{attr}.{n}.{output}" for n in json.loads(names.stdout)]
                elif "does not provide attribute" not in names.stderr:
                    sys.stderr.write(names.stderr)
                    failed.append(f"{flake}#{attr}")
            if not targets:
                continue
            print(f"building {' '.join(targets)}", flush=True)
            if subprocess.run([*NIX, "build", "--no-link", *candidate, *targets]).returncode:
                failed += targets
    for target in failed:
        print(f"FAILED {target}")
    if not failed:
        print(f"all participants build against {CANDIDATE}; `gi baseline promote` moves baseline there")
    return 1 if failed else 0


def promote(flakes):
    repo = utils_repo(flakes)
    if run("git", "-C", repo, "merge-base", "--is-ancestor", "baseline", CANDIDATE).returncode:
        sys.exit(f"gi: {CANDIDATE} does not contain baseline; refusing to move baseline sideways")
    old = run("git", "-C", repo, "rev-parse", "baseline").stdout.strip()
    moved = run("git", "-C", repo, "branch", "-f", "baseline", CANDIDATE)
    if moved.returncode:
        sys.exit(moved.stderr.strip())
    new = run("git", "-C", repo, "rev-parse", "baseline").stdout.strip()
    print(f"baseline {short(old)} -> {short(new)}; each participant takes it with "
          f"`nix flake update {UTILS}` when its owner chooses")
    return 0


def compare(home_file, generation=None):
    """At activation: one line per difference from the host's baseline. Never fails."""
    with open(home_file) as f:
        home = json.load(f)
    age = days(home["lastModified"])
    if age > REMIND_DAYS:
        print(f"gi: this home's nixpkgs ({short(home['nixpkgs'])}) is {age} days old; "
              f"`gi drift` shows whether baseline has moved")
    try:
        with open(HOST_BASELINE) as f:
            host = json.load(f)
    except FileNotFoundError:
        return 0  # not a Gamindustri host, or one without graphics
    except (OSError, ValueError) as e:
        print(f"gi: cannot read {HOST_BASELINE}: {e}")
        return 0
    if host.get("nixpkgs") != home["nixpkgs"]:
        apart = ""
        if "lastModified" in host:
            gap = (home["lastModified"] - host["lastModified"]) // 86400
            apart = f", {abs(gap)} days {'newer' if gap > 0 else 'older'}" if gap else ", same day"
        print(f"gi: this home's nixpkgs {short(home['nixpkgs'])} differs from the host's "
              f"{short(host.get('nixpkgs'))}{apart} (utils {short(home.get('utils'))} vs {short(host.get('utils'))})")
    if generation and host.get("glibc"):
        bad = gl_check(generation, host["glibc"])
        if bad:
            names = ", ".join(n for _, n in bad[:3]) + (", ..." if len(bad) > 3 else "")
            print(f"gi: warning: {len(bad)} paths link GL/Vulkan against a glibc older than the host driver's "
                  f"{host['glibc']} and may crash when they load it: {names} (`gi gl-check {generation} {host['glibc']}`)")
    return 0


# --- gates -------------------------------------------------------------------------------------

def store_name(path):
    return re.sub(r"^(/nix/store/)?[a-z0-9]{32}-", "", path.rsplit("/", 1)[-1])


def drv_diff(old, new):
    """The leaves where two derivation graphs diverge. Matches inputs by name and stops at depth 9."""
    def refs(p):
        return subprocess.check_output(["nix-store", "-q", "--references", p], text=True).split()

    seen = set()

    def step(a, b, depth=0):
        if a == b or (a, b) in seen or depth > 9:
            return
        seen.add((a, b))
        ra, rb = set(refs(a)), set(refs(b))
        gone_paths = {store_name(x): x for x in ra - rb}
        new_paths = {store_name(x): x for x in rb - ra}
        both = [k for k in gone_paths if k in new_paths and k.endswith(".drv")]
        gone, added = sorted(set(gone_paths) - set(new_paths)), sorted(set(new_paths) - set(gone_paths))
        if not both or gone or added:
            src = [k for k in gone_paths if not k.endswith(".drv")]
            print("  " * depth + store_name(a), "| removed", gone[:6], "| added", added[:6],
                  "" if both else f"<- LEAF, changed inputs: {src[:5]}")
        for k in both:
            step(gone_paths[k], new_paths[k], depth + 1)

    step(old, new)
    return 0


def gl_check(generation, glibc):
    """(glibc, name) of every path that references libglvnd, the Vulkan loader or libgbm with an older glibc."""
    want = tuple(map(int, glibc.split(".")[:2]))
    raw = json.loads(subprocess.check_output([*NIX, "path-info", "-r", "--json", generation]))
    items = raw.items() if isinstance(raw, dict) else ((i["path"], i) for i in raw)
    bad = []
    for path, info in items:
        refs = [store_name(r) for r in (info or {}).get("references", [])]
        if not any(re.match(r"(libglvnd|vulkan-loader|libgbm)-", r) for r in refs):
            continue
        found = [tuple(map(int, m.groups())) for r in refs if (m := re.match(r"glibc-(\d+)\.(\d+)-\d+$", r))]
        if found and min(found) < want:
            bad.append((min(found), store_name(path)))
    return sorted(bad)


def gl_check_cli(generation, glibc):
    bad = gl_check(generation, glibc)
    for (major, minor), name in bad:
        print(f"{major}.{minor}  {name}")
    print(f"{len(bad)} older than {glibc}")
    return 0


def main(argv):
    match argv:
        case ["drift", *flakes]:
            return drift(participants(flakes))
        case ["baseline", "check", *flakes]:
            return check(participants(flakes))
        case ["baseline", "promote", *flakes]:
            return promote(participants(flakes))
        case ["baseline", "compare", home, *generation] if len(generation) <= 1:
            try:
                return compare(home, *generation)
            except Exception as e:  # activation must never fail on a report
                print(f"gi: baseline compare failed: {e}")
                return 0
        case ["drv-diff", old, new]:
            return drv_diff(old, new)
        case ["gl-check", generation, glibc]:
            return gl_check_cli(generation, glibc)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
