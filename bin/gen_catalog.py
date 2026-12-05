#!/usr/bin/env python3
"""Builds CATALOG.md, the Skills.zip index (name + description + path of every SKILL.md)."""
import os, sys, re

MAXDESC = 220

def parse_frontmatter(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except Exception:
        return None, None
    lines = text.splitlines()
    # frontmatter block
    if not lines or lines[0].strip() != "---":
        return None, None
    fm = []
    for ln in lines[1:]:
        if ln.strip() == "---":
            break
        fm.append(ln)
    name = None
    desc = None
    i = 0
    while i < len(fm):
        ln = fm[i]
        m = re.match(r'^(name|description)\s*:\s*(.*)$', ln)
        if not m:
            i += 1
            continue
        key, val = m.group(1), m.group(2)
        val = val.strip()
        # block scalar > or |
        if val in (">", "|", ">-", "|-", ">+", "|+"):
            block = []
            j = i + 1
            while j < len(fm) and (fm[j].startswith(("  ", "\t")) or fm[j].strip() == ""):
                block.append(fm[j].strip())
                j += 1
            val = " ".join(x for x in block if x)
            i = j
        else:
            # strip quotes; join lines if a quote is left open
            if val[:1] in ("'", '"'):
                q = val[0]
                if len(val) >= 2 and val.endswith(q):
                    val = val[1:-1]
                    i += 1
                else:
                    acc = [val[1:]]
                    j = i + 1
                    while j < len(fm):
                        if fm[j].rstrip().endswith(q):
                            acc.append(fm[j].rstrip()[:-1])
                            j += 1
                            break
                        acc.append(fm[j])
                        j += 1
                    val = " ".join(acc)
                    i = j
            else:
                i += 1
        val = re.sub(r"\s+", " ", val).strip()
        if key == "name":
            name = val
        else:
            desc = val
    return name, desc

def index_collection(root):
    out = []
    for dirpath, _, files in os.walk(root):
        if "SKILL.md" in files:
            p = os.path.join(dirpath, "SKILL.md")
            name, desc = parse_frontmatter(p)
            if not name:
                name = os.path.basename(dirpath)
            if not desc:
                desc = "(no description)"
            if len(desc) > MAXDESC:
                desc = desc[:MAXDESC].rstrip() + "..."
            out.append((name, desc, p))
    out.sort(key=lambda x: x[0].lower())
    return out

def main():
    # args: label=path pairs
    collections = []
    for arg in sys.argv[1:]:
        label, _, root = arg.partition("=")
        collections.append((label, root))
    print("# CATALOG — Skills.zip index")
    print()
    print("Skills stored OUTSIDE the agent context. One line per skill:")
    print("`name | description | absolute_path_to_SKILL.md`.")
    print("Search it with search.py; to use a skill, read its SKILL.md and follow it.")
    print()
    total = 0
    for label, root in collections:
        items = index_collection(root)
        total += len(items)
        print(f"## {label} ({len(items)} skills)")
        print()
        for name, desc, p in items:
            print(f"- `{name}` | {desc} | `{p}`")
        print()
    print(f"<!-- total: {total} skills -->")

if __name__ == "__main__":
    main()
