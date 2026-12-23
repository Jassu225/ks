#!/bin/bash
# Checks every plugin in this repository, in both apps: each has a Codex form
# (.codex-plugin/plugin.json, no plugin.json at its root), the same version in
# its two manifests and its marketplace entry, and only "block" as an
# onFailure value (any other makes Codex drop the whole hooks file). Then runs
# each plugin's own tests/run.sh, where it has one. Run: tests/plugins.sh
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MARKET="$REPO/.claude-plugin/marketplace.json"
FAIL=0
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
for name in $(jq -r '.plugins[].name' "$MARKET"); do
  dir="$REPO/$(jq -r --arg n "$name" '.plugins[] | select(.name == $n) | .source' "$MARKET")"
  v=$(jq -r .version "$dir/.claude-plugin/plugin.json" 2>/dev/null)
  [ -f "$dir/.codex-plugin/plugin.json" ] || { bad "$name: no .codex-plugin/plugin.json"; continue; }
  [ ! -e "$dir/plugin.json" ] || bad "$name: a plugin.json at its root (Codex would load no servers)"
  [ "$(jq -r .name "$dir/.codex-plugin/plugin.json")" = "$name" ] || bad "$name: Codex manifest has another name"
  [ "$(jq -r .version "$dir/.codex-plugin/plugin.json")" = "$v" ] || bad "$name: Codex manifest version differs from $v"
  [ "$(jq -r --arg n "$name" '.plugins[] | select(.name == $n) | .version' "$MARKET")" = "$v" ] || bad "$name: marketplace version differs from $v"
  if [ -f "$dir/hooks/hooks.json" ]; then
    bad_values=$(jq -c '[.. | objects | select(has("onFailure")) | .onFailure | select(. != "block")]' "$dir/hooks/hooks.json")
    [ "$bad_values" = "[]" ] || bad "$name: onFailure values other than block: $bad_values"
  fi
  if [ -x "$dir/tests/run.sh" ]; then
    out=$("$dir/tests/run.sh" 2>&1) || bad "$name: tests/run.sh failed:
$out"
    echo "$name $v: $(printf '%s\n' "$out" | tail -1)"
  else
    echo "$name $v: manifests ok"
  fi
done
[ "$FAIL" -eq 0 ] && echo "all plugins pass" || { echo "$FAIL failed"; exit 1; }
