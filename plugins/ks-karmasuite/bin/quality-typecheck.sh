#!/bin/bash
# The ks-karmasuite plugin's bin/ is on PATH in a session; this runs scripts/quality-typecheck.sh.
# It runs the script from the plugin's live folder (keel root ks-karmasuite), not
# from its own: after an update and /reload-plugins, Claude Code leaves the old
# version's bin/ in front on PATH. Without keel, or when that folder lacks the
# script, it falls back to its own copy.
own="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
live="$(keel root ks-karmasuite 2>/dev/null)"
[ -n "$live" ] && [ -f "$live/scripts/quality-typecheck.sh" ] || live="$own"
exec "$live/scripts/quality-typecheck.sh" "$@"
