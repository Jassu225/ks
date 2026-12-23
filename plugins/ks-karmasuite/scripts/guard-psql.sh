#!/bin/bash
# PreToolUse hook of the ks-karmasuite plugin, for Bash (hooks/hooks.json), in
# Claude Code and in Codex: psql on a local database runs freely; psql on any
# other host asks the user first. In Codex, where a hook can't ask, it is
# refused, and the agent gives the user the command to run themselves. The Neon guard (protect-neon-branch.sh) sees only Neon's MCP tools, so
# without this a `psql` with a production connection string would run unasked.
#
# Local, no output: host localhost, 127.x, ::1, a socket path, or none at all
# (and no PGHOST naming another). Another host: "ask", naming the host only.
# Host can't be told (a variable not set in the same command, a command
# substitution, a service file): "ask", saying why. The reason never carries
# a connection string, a user or a password.
#
# It runs before every Bash call, so a command without `psql` in it leaves
# here at once; the reading is guard-psql.py's.
#
# Limits: the Bash tool only (Codex reports its shell calls as Bash too); a
# script (tsx, npx, node) can still reach a database without psql.
#
# Its output is JSON only, or nothing: plain text would be taken as "allow" in
# Codex even with the hook entry's "onFailure": "block".
#
#   guard-psql.sh --self-test     runs the cases in guard-psql.py
if [ "${1:-}" = "--self-test" ]; then
  exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/guard-psql.py" --self-test
fi
INPUT=$(cat)
case "$INPUT" in (*psql*) ;; (*) exit 0 ;; esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if ! command -v python3 >/dev/null 2>&1; then
  # Codex sends a turn_id with every tool call (as a key: in a command it would
  # be escaped, \"turn_id\"), and can't ask.
  case "$INPUT$([ "${KEEL_APP:-}" = codex ] && printf '"turn_id":')" in
    (*'"turn_id":'*|*'"turn_id" :'*)
      printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"The psql guard needs python3, which is not on PATH, so it cannot tell which database this command reaches. Refused, because this app cannot ask first. Do not run it another way: give the user the command, so they can run it themselves."}}' ;;
    (*)
      printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"The psql guard needs python3, which is not on PATH, so it cannot tell which database this command reaches. Allow it?"}}' ;;
  esac
  exit 0
fi
printf '%s' "$INPUT" | exec python3 "$SCRIPT_DIR/guard-psql.py"
