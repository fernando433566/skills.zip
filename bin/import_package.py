#!/usr/bin/env python3
"""Move the skills of a pi package into Skills.zip, keeping the rest of the package.

The package stays installed and keeps its extensions, prompts (slash commands) and themes.
Only its skills stop being loaded at startup: they are registered as an external
collection in external.conf and found on demand with search.py.

Packages that ship an EXTENSION are refused by default: an extension's skills usually
document the extension's own tools and commands, and the model needs them loaded to use
them. Use --allow-extension only after the user confirms the extension does not depend on
the package's skills (for example, it only adds hooks or a diagnostic command).

Usage:
  python3 -I import_package.py SOURCE            # SOURCE exactly as it appears in settings.json "packages"
  python3 -I import_package.py SOURCE --dry-run
  python3 -I import_package.py SOURCE --allow-extension
  python3 -I import_package.py SOURCE --revert   # load the package skills at startup again
  python3 -I import_package.py --list            # list installed packages

Examples of SOURCE: git:github.com/owner/repo   npm:some-package   npm:@scope/pkg   /local/path
"""
import json, os, re, shutil, subprocess, sys, time

VAULT = os.path.dirname(os.path.abspath(__file__))
SETTINGS = os.path.expanduser(os.environ.get("PI_SETTINGS", "~/.pi/agent/settings.json"))
AGENT_DIR = os.path.dirname(SETTINGS)
EXTERNAL = os.path.join(VAULT, "external.conf")


def die(msg, code=1):
    sys.stdout.flush()
    print(msg, file=sys.stderr)
    sys.exit(code)


def entry_source(e):
    return e if isinstance(e, str) else (e.get("source") if isinstance(e, dict) else None)


def package_dir(source):
    """Where pi keeps the package files on disk."""
    if source.startswith("npm:"):
        spec = source[4:]
        # strip a version: @scope/name@1.2 -> @scope/name ; name@1.2 -> name
        m = re.match(r"^(@[^/]+/[^@]+|[^@]+)", spec)
        name = m.group(1) if m else spec
        return os.path.join(AGENT_DIR, "npm", "node_modules", name)
    if source.startswith("git:") or re.match(r"^(https?|ssh)://", source) or source.startswith("git@"):
        s = re.sub(r"^git:", "", source)
        s = re.sub(r"^(https?|ssh)://", "", s)
        s = re.sub(r"^git@([^:]+):", r"\1/", s)
        s = re.sub(r"@[^/]*$", "", s)  # strip @ref
        s = re.sub(r"\.git$", "", s)
        return os.path.join(AGENT_DIR, "git", s)
    return os.path.abspath(os.path.expanduser(source))


def package_skill_dirs(pdir):
    """Skill folders declared by the package (package.json "pi".skills), or the skills/ convention."""
    dirs, notes = [], []
    pj = os.path.join(pdir, "package.json")
    declared = None
    if os.path.isfile(pj):
        try:
            with open(pj, encoding="utf-8") as f:
                declared = (json.load(f).get("pi") or {}).get("skills")
        except Exception as e:
            notes.append(f"could not read package.json: {e}")
    if declared is None:
        declared = ["skills"] if os.path.isdir(os.path.join(pdir, "skills")) else []
    for d in declared:
        if any(ch in d for ch in "*?[!"):
            notes.append(f"skipping glob pattern '{d}' (not supported, add it to external.conf by hand)")
            continue
        p = os.path.normpath(os.path.join(pdir, d))
        if os.path.isdir(p):
            dirs.append(p)
        else:
            notes.append(f"declared skills path not found: {p}")
    return dirs, notes


CODE_EXT = (".ts", ".js", ".mjs", ".cjs", ".mts", ".cts")


def package_extension_files(pdir):
    """Extension source files declared by the package (package.json "pi".extensions, or extensions/)."""
    declared = None
    pj = os.path.join(pdir, "package.json")
    if os.path.isfile(pj):
        try:
            with open(pj, encoding="utf-8") as f:
                declared = (json.load(f).get("pi") or {}).get("extensions")
        except Exception:
            declared = None
    if declared is None:
        declared = ["extensions"] if os.path.isdir(os.path.join(pdir, "extensions")) else []
    files = []
    for d in declared:
        if any(ch in d for ch in "*?[!"):
            d = re.split(r"[*?\[!]", d)[0] or "."
        p = os.path.normpath(os.path.join(pdir, d))
        if os.path.isfile(p):
            files.append(p)
        elif os.path.isdir(p):
            for root, dirs, fs in os.walk(p):
                dirs[:] = [x for x in dirs if x != "node_modules"]
                files += [os.path.join(root, x) for x in fs if x.endswith(CODE_EXT)]
    return sorted(set(files))


def extension_registrations(files):
    """Names of the tools and commands an extension registers (best effort, for information)."""
    tools, cmds = set(), set()
    for f in files:
        try:
            src = open(f, encoding="utf-8", errors="replace").read()
        except Exception:
            continue
        cmds.update(re.findall(r"registerCommand\(\s*[\"'`]([\w:.-]+)", src))
        for m in re.finditer(r"registerTool\(", src):
            n = re.search(r"name\s*:\s*[\"'`]([\w.-]+)", src[m.end():m.end() + 400])
            if n:
                tools.add(n.group(1))
    return sorted(tools), sorted(cmds)


def read_external():
    if not os.path.isfile(EXTERNAL):
        return []
    with open(EXTERNAL, encoding="utf-8") as f:
        return f.read().splitlines()


def write_external(lines):
    with open(EXTERNAL, "w", encoding="utf-8") as f:
        f.write("\n".join(lines).rstrip("\n") + "\n")


def backup_settings():
    b = f"{SETTINGS}.bak-{time.strftime('%Y%m%d-%H%M%S')}"
    shutil.copy2(SETTINGS, b)
    return b


def main():
    args = sys.argv[1:]
    dry = "--dry-run" in args
    revert = "--revert" in args
    allow_ext = "--allow-extension" in args
    args = [a for a in args if a not in ("--dry-run", "--revert", "--allow-extension")]
    if not os.path.isfile(SETTINGS):
        die(f"pi settings not found: {SETTINGS} (set PI_SETTINGS)")
    with open(SETTINGS, encoding="utf-8") as f:
        settings = json.load(f)
    pkgs = settings.get("packages", [])

    if args == ["--list"] or not args:
        print("Installed pi packages (settings.json):")
        for e in pkgs:
            src = entry_source(e)
            pdir = package_dir(src)
            tags = []
            if isinstance(e, dict) and e.get("skills") == []:
                tags.append("skills in Skills.zip")
            if os.path.isdir(pdir):
                n = sum(1 for d in package_skill_dirs(pdir)[0] for _, _, fs in os.walk(d) if "SKILL.md" in fs)
                tags.append(f"{n} skills")
                if package_extension_files(pdir):
                    tags.append("has extension")
            print(f"  {src}" + (f"   [{', '.join(tags)}]" if tags else ""))
        return 0 if args else 1

    source = args[0]
    idx = next((i for i, e in enumerate(pkgs) if entry_source(e) == source), None)
    if idx is None:
        die(f"'{source}' is not in settings.json packages. Use --list to see the exact names.")

    label = re.sub(r"[^A-Za-z0-9._-]", "-", os.path.basename(package_dir(source).rstrip("/"))) or "package"
    marker = f"# package: {source}"

    if revert:
        e = pkgs[idx]
        if isinstance(e, dict) and "skills" in e:
            e = dict(e)
            del e["skills"]
            pkgs[idx] = e["source"] if set(e) == {"source"} else e
        lines, out, skip = read_external(), [], False
        for ln in lines:
            if ln.strip() == marker:
                skip = True
                continue
            if skip and ln.strip() and not ln.lstrip().startswith("#"):
                continue  # entries that belong to this package
            skip = False
            out.append(ln)
        if dry:
            print(f"[dry-run] would restore skill loading for {source} and remove its external.conf entries")
            return 0
        b = backup_settings()
        with open(SETTINGS, "w", encoding="utf-8") as f:
            json.dump(settings, f, indent=2)
            f.write("\n")
        write_external(out)
        subprocess.run(["bash", os.path.join(VAULT, "regen.sh")], check=False)
        print(f"Reverted. settings.json backup: {b}\nRun /reload in pi.")
        return 0

    pdir = package_dir(source)
    if not os.path.isdir(pdir):
        die(f"Package files not found at {pdir}")
    dirs, notes = package_skill_dirs(pdir)
    for n in notes:
        print("note:", n)
    if not dirs:
        die("This package declares no skills; nothing to do.")
    count = sum(1 for d in dirs for _, _, fs in os.walk(d) if "SKILL.md" in fs)

    ext_files = package_extension_files(pdir)
    if ext_files:
        tools, cmds = extension_registrations(ext_files)
        print(f"This package ships an extension ({len(ext_files)} file(s)).")
        if tools:
            print("  tools it registers:    " + ", ".join(tools))
        if cmds:
            print("  commands it registers: /" + ", /".join(cmds))
        if not allow_ext:
            die("Not imported: skills that belong to an extension must stay loaded, because they usually\n"
                "teach the model how to use that extension's tools and commands. If the user confirms the\n"
                "extension does not depend on these skills, re-run with --allow-extension.")
        print("  --allow-extension given: importing anyway.")

    new_lines = [marker] + [f"{label if len(dirs) == 1 else label + '-' + os.path.basename(d)}={d}" for d in dirs]
    print(f"Package: {source}\n  files: {pdir}\n  skills: {count} in {len(dirs)} folder(s)")
    for ln in new_lines[1:]:
        print(f"  external.conf += {ln}")
    print('  settings.json: this package gets "skills": [] (extensions, prompts and themes stay loaded)')
    if dry:
        print("[dry-run] nothing changed")
        return 0

    e = pkgs[idx]
    e = {"source": e} if isinstance(e, str) else dict(e)
    e["skills"] = []
    pkgs[idx] = e
    b = backup_settings()
    with open(SETTINGS, "w", encoding="utf-8") as f:
        json.dump(settings, f, indent=2)
        f.write("\n")
    lines = [ln for ln in read_external() if ln.strip() != marker and not any(ln.strip() == x for x in new_lines[1:])]
    write_external(lines + [""] + new_lines)
    subprocess.run(["bash", os.path.join(VAULT, "regen.sh")], check=False)
    print(f"Done. settings.json backup: {b}\nRun /reload in pi so these skills stop being loaded at startup.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
