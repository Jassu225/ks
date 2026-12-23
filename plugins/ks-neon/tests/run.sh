#!/bin/bash
# Tests of the ks-neon plugin: its manifests, its hooks file, and the Neon
# guard as Claude Code and Codex call it. Run from anywhere: tests/run.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MARKET="$ROOT/../../.claude-plugin/marketplace.json"
FAIL=0; PASS=0
ok()   { PASS=$((PASS + 1)); }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$*"; }
check() { if [ "$2" = "$3" ]; then ok; else bad "$1: got '$2', want '$3'"; fi; }

# --- manifests ---------------------------------------------------------------
V_CLAUDE=$(jq -r .version "$ROOT/.claude-plugin/plugin.json")
check "codex manifest version" "$(jq -r .version "$ROOT/.codex-plugin/plugin.json")" "$V_CLAUDE"
check "marketplace version" "$(jq -r '.plugins[] | select(.name == "ks-neon") | .version' "$MARKET")" "$V_CLAUDE"
check "codex manifest name" "$(jq -r .name "$ROOT/.codex-plugin/plugin.json")" ks-neon
check "codex manifest hooks" "$(jq -r .hooks "$ROOT/.codex-plugin/plugin.json")" ./hooks/hooks.json
check "codex manifest servers" "$(jq -r .mcpServers "$ROOT/.codex-plugin/plugin.json")" ./.mcp.json
[ ! -e "$ROOT/plugin.json" ] && ok || bad "a plugin.json at the root: Codex would load no servers"
check "claude manifest has no servers" "$(jq 'has("mcpServers")' "$ROOT/.claude-plugin/plugin.json")" false

# --- hooks file --------------------------------------------------------------
H="$ROOT/hooks/hooks.json"
# An unknown onFailure value makes Codex drop the whole file without a word.
check "onFailure values" "$(jq -c '[.. | objects | select(has("onFailure")) | .onFailure] | unique' "$H")" '["block"]'
for s in protect-neon-branch.sh; do
  check "$s blocks on failure" "$(jq -r --arg s "$s" '[.hooks.PreToolUse[].hooks[] | select(.command | contains($s)) | .onFailure] | join(",")' "$H")" block
done
for c in $(jq -r '.. | objects | select(has("command")) | .command' "$H" | sed 's/.*CLAUDE_PLUGIN_ROOT}\///; s/"$//'); do
  [ -x "$ROOT/$c" ] && ok || bad "hook command $c is not an executable file"
done

# --- Neon guard --------------------------------------------------------------
PROD=br-round-breeze-217777
# neon_case <label> <want: deny|allow|fail> <plugin dir> <tool> <codex: 0|1> [tool_input json] [env…]
neon_case() {
  local label="$1" want="$2" dir="$3" tool="$4" codex="$5" input="${6:-}"
  shift 5; [ $# -gt 0 ] && shift
  [ -n "$input" ] || input="{\"branch_id\":\"$PROD\",\"sql\":\"select 1\"}"
  local call; call=$(jq -nc --arg t "$tool" --argjson i "$input" --arg c "$codex" \
    '{hook_event_name: "PreToolUse", tool_name: $t, tool_input: $i} + (if $c == "1" then {turn_id: "t-1", model: "m"} else {} end)')
  local out code
  out=$(printf '%s' "$call" | env -u KEEL_APP CLAUDE_PLUGIN_ROOT="$dir" "$@" "$dir/scripts/protect-neon-branch.sh" 2>/dev/null); code=$?
  local got=allow
  if [ $code -ne 0 ]; then got=fail
  elif [ -n "$out" ]; then
    got=$(jq -r '.hookSpecificOutput.permissionDecision // "unreadable"' <<<"$out" 2>/dev/null || echo unreadable)
  fi
  check "neon: $label" "$got" "$want"
}
C=0; X=1
neon_case "claude, own read-only, prod"            allow "$ROOT" mcp__plugin_ks-neon_neon-ro__run_sql $C
neon_case "claude, own writable, prod"             deny  "$ROOT" mcp__plugin_ks-neon_neon__run_sql $C
neon_case "claude, Codex-form name, prod"          deny  "$ROOT" mcp__neon_ro__run_sql $C
neon_case "claude, another plugin's read-only"     deny  "$ROOT" mcp__plugin_ks-karmasuite_neon-ro__run_sql $C
neon_case "claude, writable, dev branch"           allow "$ROOT" mcp__plugin_ks-neon_neon__run_sql $C '{"branch_id":"br-dev-1","sql":"select 1"}'
neon_case "claude, writable, no branch"            deny  "$ROOT" mcp__plugin_ks-neon_neon__run_sql $C '{"sql":"select 1"}'
neon_case "codex, read-only, prod"                 allow "$ROOT" mcp__neon_ro__run_sql $X
neon_case "codex, writable, prod"                  deny  "$ROOT" mcp__neon__run_sql $X
neon_case "codex, writable, compute"               deny  "$ROOT" mcp__neon__run_sql $X '{"branch_id":"br-dev-1","compute_id":"ep-young-night-859618"}'
neon_case "codex, clashing name with hex"          deny  "$ROOT" mcp__neon_ro_7ffa033a711b__run_sql $X
neon_case "codex, Claude-form name, prod"          deny  "$ROOT" mcp__plugin_ks-neon_neon-ro__run_sql $X
neon_case "codex, writable, dev branch"            allow "$ROOT" mcp__neon__run_sql $X '{"branch_id":"br-dev-1","sql":"select 1"}'
neon_case "codex, writable, no branch"             deny  "$ROOT" mcp__neon__run_sql $X '{"sql":"select 1"}'
neon_case "codex, project change"                  deny  "$ROOT" mcp__neon__delete_project $X '{"project_id":"shiny-king-488253"}'
neon_case "KEEL_APP=codex, read-only, prod"        allow "$ROOT" mcp__neon_ro__run_sql $C "" KEEL_APP=codex

# Broken copies of the plugin, in a temporary folder.
T=$(mktemp -d "${TMPDIR:-/tmp}/ks-neon-test.XXXXXX"); trap 'rm -rf "$T"' EXIT
copy() { rm -rf "$T/p"; mkdir -p "$T/p"; cp -R "$ROOT/." "$T/p/"; }
copy; echo '{"name":"ks-neon"}' >"$T/p/plugin.json"
neon_case "codex, a root plugin.json"              deny  "$T/p" mcp__neon_ro__run_sql $X
neon_case "claude, a root plugin.json (unread)"    allow "$T/p" mcp__plugin_ks-neon_neon-ro__run_sql $C
copy; jq '.mcpServers = "./other.json"' "$ROOT/.codex-plugin/plugin.json" >"$T/p/.codex-plugin/plugin.json"
neon_case "codex, manifest names other servers"    deny  "$T/p" mcp__neon_ro__run_sql $X
copy; jq 'del(.mcpServers)' "$ROOT/.codex-plugin/plugin.json" >"$T/p/.codex-plugin/plugin.json"
neon_case "codex, manifest names no servers"       allow "$T/p" mcp__neon_ro__run_sql $X
copy; jq '.mcpServers["neon-ro"].url = "https://mcp.neon.tech/mcp"' "$ROOT/.mcp.json" >"$T/p/.mcp.json"
neon_case "codex, read-only without readonly=true" deny  "$T/p" mcp__neon_ro__run_sql $X
copy; echo 'not json' >"$T/p/neon.json"
neon_case "codex, broken neon.json"                deny  "$T/p" mcp__neon__run_sql $X '{"branch_id":"br-dev-1"}'
# No jq: an error exit, no output, so "onFailure": "block" refuses the call.
mkdir -p "$T/bin"; for b in bash cat dirname; do ln -sf "$(command -v $b)" "$T/bin/$b"; done
neon_case "no jq"                                  fail  "$ROOT" mcp__neon__run_sql $X "" PATH="$T/bin"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
