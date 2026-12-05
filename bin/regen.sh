#!/usr/bin/env bash
# Rebuilds CATALOG.md, the Skills.zip index.
# Collections: every top-level folder of Skills.zip, plus the external ones listed in external.conf.
set -euo pipefail
VAULT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
args=()
for d in "$VAULT"/*/; do
  [ -d "$d" ] || continue
  args+=("$(basename "$d")=${d%/}")
done
if [ -f "$VAULT/external.conf" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    [ -n "$line" ] || continue
    label="${line%%=*}"; p="${line#*=}"
    p="${p/#\~/$HOME}"
    if [ -d "$p" ]; then
      args+=("$label=$p")
    else
      echo "warning: external collection '$label' not found: $p" >&2
    fi
  done < "$VAULT/external.conf"
fi
python3 -I "$VAULT/gen_catalog.py" "${args[@]}" > "$VAULT/CATALOG.md.tmp"
mv "$VAULT/CATALOG.md.tmp" "$VAULT/CATALOG.md"
echo "CATALOG.md rebuilt: $(grep -c '^- ' "$VAULT/CATALOG.md" || true) skills"
