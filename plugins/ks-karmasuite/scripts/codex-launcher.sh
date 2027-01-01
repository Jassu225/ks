#!/bin/bash
# ks-codex-hook: the fixed command that the person's own Codex hooks file
# (~/.codex/hooks.json) runs, put there once per Mac by `ks-codex-hooks install`
# (scripts/codex-hooks.py), which copies this file to ~/.local/bin/ks-codex-hook.
#
#   ks-codex-hook <plugin>@<marketplace> <event>     the hook's JSON on stdin
#
# Codex approves such an entry by its text (command, matcher, timeout,
# onFailure) and its place in the file, not by the scripts behind it, so a
# release of the plugin needs no new approval (measured, Codex 0.179.0).
#
# It fires in every Codex session, in every folder. Where the plugin is not
# switched on it leaves at once (exit 0, nothing on stdout). Where it is on, it
# finds the plugin's current folder (`keel root <plugin>`, at every run) and
# hands the hook to its scripts/codex-hook.sh. Where it is on but that folder
# can't be found, it refuses the call: the entry carries "onFailure": "block",
# so a crash, a timeout or a missing launcher refuses the call too.
#
# Switched on: looked up from two folders, the tool call's (the input's `cwd`,
# which follows the call's `workdir`) and the session's ($PWD); on when either
# says on, so a `workdir` elsewhere doesn't skip the guard. From each, the
# nearest .codex/config.toml upwards (the person's own ~/.codex one excluded)
# that has a plugins."<id>" table decides, with its `enabled` (no `enabled`:
# on); with none, the person's own config.toml; else off. A file that names the
# plugin is read with Python's TOML reader, so every TOML spelling counts (with
# a python3 older than 3.11, only the plain `enabled = false` under its table
# counts as off); when it can't be read, the plugin counts as on. Bash 3.2; runs under zsh's
# non-login shell, with Codex's PATH.
set -u
ID="${1:-}"; EVENT="${2:-}"
PLUGIN="${ID%@*}"
INPUT=$(cat)
CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"

refuse() {
  local why="$1"
  if [ "$EVENT" = pre-tool-use ]; then
    jq -n -c --arg r "$why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}' 2>/dev/null \
      || printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"ks-codex-hook could not run the plugin guard. Refused."}}'
    exit 0
  fi
  echo "$why" >&2; exit 2
}
[ -n "$PLUGIN" ] && [ -n "$EVENT" ] || refuse "ks-codex-hook: usage: ks-codex-hook <plugin>@<marketplace> <event>"

# "true", "false" or nothing (no plugins."<id>" table in that file).
enabled_in() {
  [ -f "$1" ] && grep -qF "$ID" "$1" 2>/dev/null || return 0
  local v rc
  v=$(python3 -I -c '
import sys
try:
    import tomllib
except ImportError:
    sys.exit(3)
with open(sys.argv[1], "rb") as f:
    p = tomllib.load(f).get("plugins", {}).get(sys.argv[2])
if isinstance(p, dict):
    print("false" if p.get("enabled", True) is False else "true")
' "$1" "$ID" 2>/dev/null); rc=$?
  # python3 before 3.11 has no TOML reader: the plain form Keel writes, read by
  # hand; anything else naming the plugin counts as on.
  [ "$rc" = 3 ] && v=$(awk -v t="[plugins.\"$ID\"]" '
    /^[[:space:]]*\[/ { s = $0; sub(/\r$/, "", s); gsub(/[[:space:]]/, "", s); on = (s == t); next }
    on && /^[[:space:]]*enabled[[:space:]]*=[[:space:]]*false([[:space:]#\r]|$)/ { print "false"; exit }
  ' "$1" 2>/dev/null)
  [ "$rc" = 0 ] && { printf '%s' "$v"; return 0; }
  echo "${v:-true}"
}

# "true" or "false" for one starting folder.
state_from() {
  local dir="$1" v=""
  while [ -n "$dir" ]; do
    if [ "$dir" != "$HOME" ]; then
      v=$(enabled_in "$dir/.codex/config.toml")
      [ -n "$v" ] && { echo "$v"; return; }
    fi
    [ "$dir" = / ] && break
    dir=$(dirname "$dir")
  done
  v=$(enabled_in "$CODEX_DIR/config.toml")
  echo "${v:-false}"
}

CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
ON=false
for d in "$CWD" "$PWD"; do
  [ -n "$d" ] && [ -d "$d" ] || continue
  [ "$(state_from "$d")" = true ] && { ON=true; break; }
done
[ "$ON" = true ] || exit 0

KEEL=$(command -v keel 2>/dev/null || echo "$HOME/.local/bin/keel")
ROOT=$("$KEEL" root "$PLUGIN" 2>/dev/null)
[ -n "$ROOT" ] && [ -x "$ROOT/scripts/codex-hook.sh" ] \
  || refuse "$PLUGIN is on here, but its folder can't be found (keel root $PLUGIN), so its guard can't run. Refused. Tell the user; don't run it another way."
printf '%s' "$INPUT" | "$ROOT/scripts/codex-hook.sh" "$EVENT"
