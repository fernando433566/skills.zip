#!/usr/bin/env python3
"""Searches the Skills.zip index (CATALOG.md) by keywords and prints only the top N matches,
so a search costs a few hundred tokens instead of reading the whole index.

Usage: python3 -I search.py keyword1 [keyword2 ...] [-n 8]
"""
import math, os, re, sys

CATALOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "CATALOG.md")
if not os.path.isfile(CATALOG):
    print("CATALOG.md not found: run regen.sh first.")
    sys.exit(1)
DESC_MAX = 160

def stem(t):
    for suf in ("ing", "ers", "er", "ed", "es", "s"):
        if t.endswith(suf) and len(t) - len(suf) >= 4:
            return t[: -len(suf)]
    return t

def main():
    args = sys.argv[1:]
    n = 8
    if "-n" in args:
        i = args.index("-n")
        try:
            n = int(args[i + 1])
        except (IndexError, ValueError):
            pass
        del args[i:i + 2]
    terms = [stem(t.lower()) for t in args if t.strip()]
    if not terms:
        print("Usage: search.py keyword1 [keyword2 ...] [-n 8]")
        return 1
    entries = []
    section = ""
    with open(CATALOG, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("## "):
                section = line[3:].split(" (")[0].strip()
                continue
            m = re.match(r"^- `([^`]+)` \| (.*) \| `([^`]+)`\s*$", line)
            if m:
                entries.append(m.groups() + (section,))
    # term rarity (IDF): common words weigh less
    N = max(len(entries), 1)
    idf = {}
    for t in terms:
        df = sum(1 for name, desc, _, _ in entries if t in name.lower() or t in desc.lower())
        idf[t] = math.log((N + 1) / (df + 1)) + 0.1
    results = []
    for name, desc, path, section in entries:
        ln, ld = name.lower(), desc.lower()
        score = 0.0
        hits = 0
        for t in terms:
            s = 0.0
            if t in ln:
                s += 3
            c = ld.count(t)
            if c:
                s += 1 + min(c - 1, 2) * 0.3
            if s:
                hits += 1
            score += s * idf[t]
        if score:
            # reward matching several different terms
            score *= 1 + 0.5 * (hits - 1)
            results.append((score, name, desc, path, section))
    results.sort(key=lambda r: (-r[0], r[1]))
    if not results:
        print("No matches in Skills.zip. Try synonyms (English keywords usually work best).")
        return 0
    total = len(results)
    for score, name, desc, path, section in results[:n]:
        if len(desc) > DESC_MAX:
            desc = desc[:DESC_MAX].rstrip() + "..."
        print(f"{name} [{section}] | {desc}\n  -> {path}")
    if total > n:
        print(f"({total - n} more matches; refine the keywords or use -n)")
    return 0

if __name__ == "__main__":
    sys.exit(main())
