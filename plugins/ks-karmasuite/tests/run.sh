#!/bin/bash
# Tests of the ks-karmasuite plugin: its manifests (Claude Code, Codex, the
# marketplace), the psql guard's cases and the docs-pull job. Run from anywhere: tests/run.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MARKET="$ROOT/../../.claude-plugin/marketplace.json"
FAIL=0; PASS=0
check() { if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL $1: got '$2', want '$3'"; fi; }

V=$(jq -r .version "$ROOT/.claude-plugin/plugin.json")
check "codex manifest version" "$(jq -r .version "$ROOT/.codex-plugin/plugin.json")" "$V"
check "marketplace version" "$(jq -r '.plugins[] | select(.name == "ks-karmasuite") | .version' "$MARKET")" "$V"
check "codex manifest name" "$(jq -r .name "$ROOT/.codex-plugin/plugin.json")" ks-karmasuite
check "no root plugin.json" "$([ -e "$ROOT/plugin.json" ] && echo yes || echo no)" no
# Keel (>=2.61.0) refuses a Codex session while this entry is missing: it must be the one codex-hooks.py appends.
check "keel userHooks entry matches the installer's" "$(jq -r '.userHooks.codex[0].command' "$ROOT/keel-plugin.json")" \
  "$(cd "$ROOT/scripts" && python3 -I -B -c 'import importlib.util as u; s = u.spec_from_file_location("c", "codex-hooks.py"); m = u.module_from_spec(s); s.loader.exec_module(m); print(m.ENTRIES[0][2]["hooks"][0]["command"])')"
check "keel userHooks event" "$(jq -r '.userHooks.codex[0].event' "$ROOT/keel-plugin.json")" PreToolUse
check "needs keel 2.61.0 for userHooks" "$(jq -r '.requires.keel' "$ROOT/keel-plugin.json")" '>=2.61.0'
# In Codex the hooks come from the person's ~/.codex/hooks.json (scripts/codex-hooks.py), not the plugin.
check "codex manifest gives no hooks" "$(jq -c .hooks "$ROOT/.codex-plugin/plugin.json")" '{}'
check "psql guard blocks on failure" "$(jq -r '[.hooks.PreToolUse[].hooks[] | select(.command | contains("guard-psql")) | .onFailure] | join(",")' "$ROOT/hooks/hooks.json")" block
check "codex manifest servers" "$(jq -r .mcpServers "$ROOT/.codex-plugin/plugin.json")" ./.mcp.json
check "no Neon connection here (ks-neon's)" "$(jq '[.mcpServers | keys[] | select(test("neon"; "i"))] | length' "$ROOT/.mcp.json")" 0
check "onFailure values" "$(jq -c '[.. | objects | select(has("onFailure")) | .onFailure] | unique' "$ROOT/hooks/hooks.json")" '["block"]'
for s in "$ROOT"/skills/*/SKILL.md; do
  # Codex puts only the first 8,000 bytes of a named skill in the context.
  check "$(basename "$(dirname "$s")") has its essentials marker within 8,000 bytes" \
    "$(head -c 8000 "$s" | grep -c '^## Steps at a glance')" 1
done
OUT=$("$ROOT/scripts/guard-psql.sh" --self-test 2>&1) && check "psql guard" ok ok || check "psql guard" "$OUT" ok
echo "$OUT" | tail -1
OUT=$("$ROOT/tests/codex-hooks.sh" 2>&1) && check "codex hooks launcher and installer" ok ok || check "codex hooks launcher and installer" "$OUT" ok
OUT=$("$ROOT/tests/docs-pull.sh" 2>&1) && check "docs-pull job" ok ok || check "docs-pull job" "$OUT" ok
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
