#!/bin/bash
# The ks-karmasuite hooks in Codex, run by ~/.local/bin/ks-codex-hook (see
# scripts/codex-launcher.sh) from the plugin's current folder:
#
#   codex-hook.sh <event>      the hook's JSON on stdin
#
# In Codex the plugin gives no hooks of its own (.codex-plugin/plugin.json:
# "hooks": {}), because Codex would ask to approve them again after every
# release; the entries in the person's ~/.codex/hooks.json call this instead.
# Claude Code still reads hooks/hooks.json. An event listed here must also be
# in scripts/codex-hooks.py's ENTRIES, or Codex never calls it.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "${1:-}" in
  pre-tool-use) exec "$HERE/guard-psql.sh" ;;
  *) cat >/dev/null; exit 0 ;;
esac
