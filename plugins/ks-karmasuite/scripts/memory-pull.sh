#!/bin/bash
# Job `memory-pull` of ks-karmasuite (keel-plugin.json): brings the shared Claude
# memory clone up to date (pull --rebase --autostash).
#
# Gets the keel job input (one JSON object) on stdin. The clone is
# project.config.plugins["ks-karmasuite"].memory.dir (`~/` expanded).
# trigger "peer" with a peerSignal (the other Mac's HEAD) that this clone already
# has: exit 0 with no network. Last line of stdout: {"summary": …}. A failure:
# the reason on stderr, exit 1. Same behaviour as keel-board's former
# src/lib/memory-sync.ts. Bash 3.2.
set -u
export GIT_TERMINAL_PROMPT=0

INPUT=$(cat)
fail() { echo "$1" >&2; exit 1; }

DIR=$(printf '%s' "$INPUT" | jq -r '.project.config.plugins["ks-karmasuite"].memory.dir // empty' 2>/dev/null)
[ -n "$DIR" ] || fail "memory-pull: project.config.plugins[\"ks-karmasuite\"].memory.dir is not set"
case "$DIR" in
  "~") DIR="$HOME" ;;
  "~/"*) DIR="$HOME/${DIR#"~/"}" ;;
  '$HOME/'*) DIR="$HOME/${DIR#'$HOME/'}" ;;
  '${HOME}/'*) DIR="$HOME/${DIR#'${HOME}/'}" ;;
esac
[ -d "$DIR/.git" ] || fail "memory-pull: $DIR is not a git clone (keel-setup memory init <repo URL>)"
cd "$DIR" || fail "memory-pull: cannot enter $DIR"

TRIGGER=$(printf '%s' "$INPUT" | jq -r '.trigger // empty' 2>/dev/null)
SIGNAL=$(printf '%s' "$INPUT" | jq -r '.peerSignal // empty' 2>/dev/null)

if [ "$TRIGGER" = "peer" ] && printf '%s' "$SIGNAL" | grep -Eq '^[0-9a-f]{7,64}$'; then
  if git cat-file -e "${SIGNAL}^{commit}" 2>/dev/null; then
    jq -n -c --arg s "already has ${SIGNAL:0:7}" '{summary: $s}'
    exit 0
  fi
fi

if git rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; then
  if ! OUT=$(git pull -q --rebase --autostash 2>&1); then
    CONFLICTS=$(git diff --name-only --diff-filter=U | tr '\n' ' ' | sed 's/ *$//; s/ /, /g')
    if [ -d "$DIR/.git/rebase-merge" ] || [ -d "$DIR/.git/rebase-apply" ]; then
      git rebase --abort >/dev/null 2>&1
    fi
    if [ -n "$CONFLICTS" ]; then
      fail "memory conflict in $CONFLICTS: resolve it in $DIR (git pull --rebase), then the next sync pushes"
    fi
    fail "git pull: $(printf '%s' "$OUT" | grep . | tail -n 3 | tr '\n' ' ' | cut -c1-300)"
  fi
fi

HEAD_ID=$(git rev-parse --short HEAD) || fail "git rev-parse HEAD failed"
jq -n -c --arg s "pulled to $HEAD_ID" '{summary: $s}'
