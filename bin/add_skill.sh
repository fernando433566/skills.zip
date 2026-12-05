#!/usr/bin/env bash
# add_skill.sh — add skills to Skills.zip and rebuild the index.
# Skills stored here are NOT loaded when pi starts: the agent finds them with search.py
# (through the always-loaded "skills-zip" router skill).
set -euo pipefail

VAULT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage: add_skill.sh SOURCE [options]

SOURCE can be:
  /local/path                       a folder with a SKILL.md, or a folder containing several skills
  owner/repo                        a GitHub repo (installs every skill it contains)
  owner/repo@skill                  one skill from a repo (skills.sh format)
  https://github.com/owner/repo     repo URL (.git optional), or any cloneable git URL
  https://github.com/owner/repo/tree/BRANCH/path   a sub-folder of a repo

Options:
  --skill NAME          only this skill (frontmatter name or folder name)
  --collection NAME     Skills.zip folder to store it in (default: repo name, or "general" for local paths)
  --move                local SOURCE only: delete the original folder(s) after copying them
                        (use it to move skills out of ~/.agents/skills so they stop using context)
  --replace             replace a skill with the same name that is already in Skills.zip
  --force               install even if the frontmatter has an ERROR
  --no-validate         skip YAML validation (if pi's yaml package cannot be found)
  --dry-run             change nothing: fetch, validate and keep a copy in /tmp to review
  -h, --help            this help
EOF
  exit "${1:-0}"
}

SRC_ARG=""; SKILL=""; COLL=""; REPLACE=0; FORCE=0; DRY=0; MOVE=0; NOVALIDATE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --skill) SKILL="${2:-}"; shift 2 ;;
    --collection) COLL="${2:-}"; shift 2 ;;
    --move) MOVE=1; shift ;;
    --replace) REPLACE=1; shift ;;
    --force) FORCE=1; shift ;;
    --no-validate) NOVALIDATE=1; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage 0 ;;
    -*) echo "Unknown option: $1" >&2; usage 1 ;;
    *) [ -z "$SRC_ARG" ] && SRC_ARG="$1" || { echo "Unexpected argument: $1" >&2; usage 1; }; shift ;;
  esac
done
[ -n "$SRC_ARG" ] || usage 1

TMP="$(mktemp -d /tmp/skills-zip-add.XXXXXX)"
cleanup() { [ "$DRY" -eq 1 ] && [ -z "${LOCAL:-}" ] || rm -rf "$TMP"; }
trap cleanup EXIT

# --- resolve the source ---
REPO_URL=""; BRANCH=""; SUBPATH=""; DEFAULT_COLL="general"; LOCAL=""
if [ -e "$SRC_ARG" ]; then
  SRC="$(cd "$SRC_ARG" && pwd)"
  LOCAL=1
  case "$SRC/" in
    "$VAULT"/*) echo "SOURCE is already inside Skills.zip ($VAULT)." >&2; exit 1 ;;
  esac
  PI_AGENT_DIR="${PI_AGENT_DIR:-$HOME/.pi/agent}"
  if [ "$MOVE" -eq 1 ]; then
    case "$SRC/" in
      "$PI_AGENT_DIR"/git/*|"$PI_AGENT_DIR"/npm/*|*/node_modules/*)
        echo "Refusing --move: SOURCE belongs to a pi package. Updating the package would bring the skills back," >&2
        echo "and if the package ships an extension its skills must stay loaded. Use import_package.py instead." >&2
        exit 1 ;;
    esac
  fi
else
  [ "$MOVE" -eq 1 ] && { echo "--move only works with a local SOURCE." >&2; exit 1; }
  s="$SRC_ARG"
  if [[ "$s" =~ ^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)@(.+)$ ]]; then
    REPO_URL="https://github.com/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}.git"
    [ -z "$SKILL" ] && SKILL="${BASH_REMATCH[3]}"
  elif [[ "$s" =~ ^https?://github\.com/([^/]+)/([^/]+)/tree/([^/]+)/?(.*)$ ]]; then
    REPO_URL="https://github.com/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}.git"
    BRANCH="${BASH_REMATCH[3]}"; SUBPATH="${BASH_REMATCH[4]}"
  elif [[ "$s" =~ ^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$ ]]; then
    REPO_URL="https://github.com/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}.git"
  else
    REPO_URL="$s"
  fi
  DEFAULT_COLL="$(basename "${REPO_URL%.git}")"
  echo "Cloning $REPO_URL ${BRANCH:+(branch $BRANCH)}..."
  if [ -n "$BRANCH" ]; then
    git clone -q --depth 1 -b "$BRANCH" "$REPO_URL" "$TMP/src"
  else
    git clone -q --depth 1 "$REPO_URL" "$TMP/src"
  fi
  SRC="$TMP/src${SUBPATH:+/$SUBPATH}"
  [ -d "$SRC" ] || { echo "Path '$SUBPATH' does not exist in the repo." >&2; exit 1; }
fi

COLL="${COLL:-$DEFAULT_COLL}"
COLL="$(printf '%s' "$COLL" | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9._-]/-/g')"

# --- find and validate SKILL.md files ---
mapfile -t FILES < <(find "$SRC" -name SKILL.md -not -path '*/.git/*' -not -path '*/node_modules/*' | sort)
[ "${#FILES[@]}" -gt 0 ] || { echo "No SKILL.md found in SOURCE." >&2; exit 1; }

if [ "$NOVALIDATE" -eq 1 ]; then
  ROWS=()
  for f in "${FILES[@]}"; do ROWS+=("OK"$'\x1f'"$(basename "$(dirname "$f")")"$'\x1f'"0"$'\x1f'"$f"$'\x1f'"not validated"); done
else
  NODE="$(command -v node || true)"
  [ -n "$NODE" ] || NODE="$(ls -1 "$HOME"/.nvm/versions/node/*/bin/node 2>/dev/null | sort -V | tail -1 || true)"
  [ -n "$NODE" ] || { echo "node not found (needed to validate YAML). Install node or use --no-validate." >&2; exit 2; }
  if ! OUT="$("$NODE" "$VAULT/validate.cjs" "${FILES[@]}")"; then
    echo "Could not validate (see the error above). Set PI_YAML_MODULE or use --no-validate." >&2; exit 2
  fi
  mapfile -t ROWS <<<"$OUT"
fi

# names already in Skills.zip (external collections included)
EXISTING="$(grep -o '^- `[^`]*`' "$VAULT/CATALOG.md" 2>/dev/null | sed 's/^- `//; s/`$//' || true)"

declare -A SEEN=()
DONE=(); SKIPPED=(); MOVED=()
for row in "${ROWS[@]}"; do
  IFS=$'\x1f' read -r status name dl file detail <<<"$row"
  dir="$(dirname "$file")"
  base="$(basename "$dir")"
  label="${name:-$base}"
  if [ -n "$SKILL" ] && [ "$name" != "$SKILL" ] && [ "$base" != "$SKILL" ]; then
    continue
  fi
  if [ "$label" = "skills-zip" ]; then
    SKIPPED+=("$label: this is the Skills.zip router itself, it must stay loaded"); continue
  fi
  if [ -n "${SEEN[$label]:-}" ]; then
    SKIPPED+=("$label: duplicated inside SOURCE (${dir#$SRC/})"); continue
  fi
  SEEN[$label]=1
  if [ "$status" = "ERROR" ] && [ "$FORCE" -eq 0 ]; then
    SKIPPED+=("$label: invalid frontmatter -> $detail (fix it or use --force)"); continue
  fi
  if [ "$status" = "WARN" ]; then echo "WARNING $label: $detail"; fi
  if printf '%s\n' "$EXISTING" | grep -qxF -e "$label"; then
    if [ "$REPLACE" -eq 0 ]; then
      SKIPPED+=("$label: already in Skills.zip (use --replace)"); continue
    fi
    old="$(grep -F -e "- \`$label\` |" "$VAULT/CATALOG.md" | sed 's/.*| `\(.*\)`$/\1/' | head -1)"
    olddir="$(dirname "$old")"
    case "$olddir" in
      "$VAULT"/*) [ "$DRY" -eq 1 ] || rm -rf "$olddir" ;;
      *) SKIPPED+=("$label: the existing one is not inside Skills.zip ($olddir), leaving it alone"); continue ;;
    esac
  fi
  dest="$VAULT/$COLL/$label"
  scripts="$(find "$dir" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.js' -o -name '*.cjs' -o -name '*.mjs' -o -name '*.ts' -o -perm -u+x \) -not -path '*/.git/*' | sed "s|^$dir/||" | tr '\n' ' ')"
  if [ "$DRY" -eq 1 ]; then
    movenote=""
    if [ "$MOVE" -eq 1 ]; then movenote="  (original would be deleted)"; fi
    DONE+=("$label -> $dest  [review: $dir]${scripts:+  SCRIPTS: $scripts}$movenote")
    continue
  fi
  mkdir -p "$VAULT/$COLL"
  cp -a "$dir" "$dest"
  rm -rf "$dest/.git"
  printf '%s\t%s\t%s\t%s\n' "$label" "$COLL" "$SRC_ARG" "$(date +%F)" >> "$VAULT/SOURCES.tsv"
  DONE+=("$label -> $dest${scripts:+  (contains scripts: $scripts)}")
  if [ "$MOVE" -eq 1 ] && [ -n "$LOCAL" ]; then
    rm -rf "$dir"
    MOVED+=("$dir")
  fi
done

echo
if [ "$DRY" -eq 1 ]; then
  echo "== DRY-RUN: ${#DONE[@]} skill(s) would be added to collection '$COLL' =="
else
  echo "== Added ${#DONE[@]} skill(s) to collection '$COLL' =="
fi
for x in "${DONE[@]}"; do echo "  + $x"; done
if [ "${#SKIPPED[@]}" -gt 0 ]; then
  echo "== Skipped ${#SKIPPED[@]} =="
  for x in "${SKIPPED[@]}"; do echo "  - $x"; done
fi
if [ "${#MOVED[@]}" -gt 0 ]; then
  echo "== Originals deleted (moved) =="
  for x in "${MOVED[@]}"; do echo "  x $x"; done
  if [ -f "$HOME/.agents/.skill-lock.json" ]; then
    for x in "${MOVED[@]}"; do
      n="$(basename "$x")"
      if grep -q "\"$n\"" "$HOME/.agents/.skill-lock.json"; then echo "  note: '$n' is listed in ~/.agents/.skill-lock.json; 'npx skills update' may reinstall it in ~/.agents/skills"; fi
    done
  fi
  echo "Run /reload in pi so the moved skills stop being loaded at startup."
fi

if [ "$DRY" -eq 1 ]; then
  [ -z "$LOCAL" ] && echo "Copy to review: $TMP  (delete it when done: rm -rf $TMP)"
  exit 0
fi
[ "${#DONE[@]}" -gt 0 ] || { echo "Nothing was added."; exit 1; }
bash "$VAULT/regen.sh"
