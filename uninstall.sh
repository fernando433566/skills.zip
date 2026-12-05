#!/usr/bin/env bash
# Removes the Skills.zip router skill and its AGENTS.md block.
# Your stored skills are NOT deleted: the Skills.zip folder is left in place.
set -euo pipefail
ZIP_HOME="${SKILLS_ZIP_HOME:-$HOME/skills-zip}"
SKILLS_DIR="$HOME/.agents/skills"
AGENTS_MD="$HOME/.pi/agent/AGENTS.md"
while [ $# -gt 0 ]; do
  case "$1" in
    --home) ZIP_HOME="${2:?}"; shift 2 ;;
    --skills-dir) SKILLS_DIR="${2:?}"; shift 2 ;;
    --agents-file) AGENTS_MD="${2:?}"; shift 2 ;;
    -h|--help) echo "Usage: ./uninstall.sh [--home DIR] [--skills-dir DIR] [--agents-file FILE]"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

rm -rf "$SKILLS_DIR/skills-zip" && echo "Removed router skill: $SKILLS_DIR/skills-zip"
if [ -f "$AGENTS_MD" ] && grep -q "skills-zip:begin" "$AGENTS_MD"; then
  cp "$AGENTS_MD" "$AGENTS_MD.bak-$(date +%Y%m%d-%H%M%S)"
  python3 -I - "$AGENTS_MD" <<'PYEOF'
import re, sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
t = re.sub(r"\n*<!-- skills-zip:begin -->.*?<!-- skills-zip:end -->\n?", "\n", t, flags=re.S)
open(p, "w", encoding="utf-8").write(t.rstrip("\n") + "\n")
PYEOF
  echo "Removed the Skills.zip block from $AGENTS_MD (backup next to it)"
fi
cat <<EOF

Your skills are still in $ZIP_HOME.
- To load some of them at startup again, copy their folders back to $SKILLS_DIR.
- Packages imported with import_package.py: run
    python3 -I $ZIP_HOME/import_package.py "SOURCE" --revert
  before deleting $ZIP_HOME (or restore ~/.pi/agent/settings.json from a backup).
EOF
