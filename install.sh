#!/usr/bin/env bash
# Skills.zip installer for pi coding agent.
# Creates an empty Skills.zip folder, installs the always-loaded "skills-zip" router skill
# and, optionally, adds the Skills.zip block to pi's global AGENTS.md.
# It never moves your existing skills: do that later with add_skill.sh --move / import_package.py.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZIP_HOME="${SKILLS_ZIP_HOME:-$HOME/skills-zip}"
SKILLS_DIR="$HOME/.agents/skills"
AGENTS_MD="$HOME/.pi/agent/AGENTS.md"
PATCH_AGENTS=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

  --home DIR          where Skills.zip lives (default: ~/skills-zip, or $SKILLS_ZIP_HOME)
  --skills-dir DIR    folder pi scans for skills, where the router goes (default: ~/.agents/skills)
  --agents-md         also add the Skills.zip block to pi's global AGENTS.md (a backup is made)
  --agents-file FILE  AGENTS.md to patch (default: ~/.pi/agent/AGENTS.md); implies --agents-md
  -h, --help          this help

Re-running it updates the scripts and the router skill; your stored skills are kept.
EOF
  exit "${1:-0}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --home) ZIP_HOME="${2:?}"; shift 2 ;;
    --skills-dir) SKILLS_DIR="${2:?}"; shift 2 ;;
    --agents-md) PATCH_AGENTS=1; shift ;;
    --agents-file) AGENTS_MD="${2:?}"; PATCH_AGENTS=1; shift 2 ;;
    -h|--help) usage 0 ;;
    *) echo "Unknown option: $1" >&2; usage 1 ;;
  esac
done

for cmd in python3 git; do
  command -v "$cmd" >/dev/null || { echo "Missing dependency: $cmd" >&2; exit 1; }
done
command -v node >/dev/null || echo "note: node not found in PATH; add_skill.sh needs it to validate YAML (or use --no-validate)."

SKILLS_DIR="$(mkdir -p "$SKILLS_DIR" && cd "$SKILLS_DIR" && pwd)"
ZIP_HOME="$(mkdir -p "$ZIP_HOME" && cd "$ZIP_HOME" && pwd)"
case "$ZIP_HOME/" in
  "$SKILLS_DIR"/*) echo "Skills.zip must NOT be inside $SKILLS_DIR (pi would load everything)." >&2; exit 1 ;;
esac

render() { # render TEMPLATE > stdout
  python3 -I -c 'import sys; print(open(sys.argv[1], encoding="utf-8").read().replace("@@SKILLS_ZIP_HOME@@", sys.argv[2]), end="")' "$1" "$ZIP_HOME"
}

echo "Skills.zip folder: $ZIP_HOME"
cp "$REPO_DIR"/bin/* "$ZIP_HOME"/
chmod +x "$ZIP_HOME"/*.sh "$ZIP_HOME"/*.py
[ -f "$ZIP_HOME/external.conf" ] || cp "$REPO_DIR/examples/external.conf.example" "$ZIP_HOME/external.conf"

mkdir -p "$SKILLS_DIR/skills-zip"
render "$REPO_DIR/skill/SKILL.md.template" > "$SKILLS_DIR/skills-zip/SKILL.md"
echo "Router skill:      $SKILLS_DIR/skills-zip/SKILL.md"

bash "$ZIP_HOME/regen.sh"

if [ "$PATCH_AGENTS" -eq 1 ]; then
  mkdir -p "$(dirname "$AGENTS_MD")"
  touch "$AGENTS_MD"
  cp "$AGENTS_MD" "$AGENTS_MD.bak-$(date +%Y%m%d-%H%M%S)"
  python3 -I - "$AGENTS_MD" "$(render "$REPO_DIR/templates/AGENTS.snippet.md")" <<'PYEOF'
import re, sys
path, block = sys.argv[1], sys.argv[2].strip() + "\n"
text = open(path, encoding="utf-8").read()
pat = re.compile(r"<!-- skills-zip:begin -->.*?<!-- skills-zip:end -->\n?", re.S)
if pat.search(text):
    text = pat.sub(block, text)
else:
    text = text.rstrip("\n") + ("\n\n" if text.strip() else "") + block
open(path, "w", encoding="utf-8").write(text)
PYEOF
  echo "AGENTS.md:         block added to $AGENTS_MD (backup next to it)"
fi

cat <<EOF

Done. Next steps:
  1. In pi run /reload (or restart pi).
  2. Add skills:      bash $ZIP_HOME/add_skill.sh owner/repo --dry-run
  3. Move loaded ones: bash $ZIP_HOME/add_skill.sh ~/.agents/skills/NAME --move --dry-run
     Package skills:   python3 -I $ZIP_HOME/import_package.py --list
  Or just ask the agent: "add owner/repo to Skills.zip" / "move my skills to Skills.zip".
EOF
if [ "$PATCH_AGENTS" -eq 0 ]; then
  echo
  echo "Tip: ./install.sh --agents-md makes the agent search Skills.zip on its own before technical tasks."
fi
