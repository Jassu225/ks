#!/bin/bash
# Job `memory-push` of ks-karmasuite (keel-plugin.json): commits what changed in
# the shared Claude memory clone, pulls (rebase) and pushes it, and prints the
# new HEAD as the job's signal so the other Macs' `memory-pull` runs.
#
# Gets the keel job input (one JSON object) on stdin. The clone is
# project.config.plugins["ks-karmasuite"].memory.dir (`~/` expanded).
# Last line of stdout: {"summary": …, "signal": "<HEAD>"} (no signal when
# nothing was pushed). A failure: the reason on stderr, exit 1.
# Same behaviour as keel-board's former src/lib/memory-sync.ts. Bash 3.2.
set -u
export GIT_TERMINAL_PROMPT=0

INPUT=$(cat)
fail() { echo "$1" >&2; exit 1; }

DIR=$(printf '%s' "$INPUT" | jq -r '.project.config.plugins["ks-karmasuite"].memory.dir // empty' 2>/dev/null)
[ -n "$DIR" ] || fail "memory-push: project.config.plugins[\"ks-karmasuite\"].memory.dir is not set"
case "$DIR" in
  "~") DIR="$HOME" ;;
  "~/"*) DIR="$HOME/${DIR#"~/"}" ;;
  '$HOME/'*) DIR="$HOME/${DIR#'$HOME/'}" ;;
  '${HOME}/'*) DIR="$HOME/${DIR#'${HOME}/'}" ;;
esac
[ -d "$DIR/.git" ] || fail "memory-push: $DIR is not a git clone (keel setup memory init <repo URL>)"
cd "$DIR" || fail "memory-push: cannot enter $DIR"

LABEL=$(printf '%s' "$INPUT" | jq -r '.device.label // "device"' 2>/dev/null)
[ -n "$LABEL" ] || LABEL="device"

done_json() { # summary [signal]
  if [ -n "${2:-}" ]; then
    jq -n -c --arg s "$1" --arg g "$2" '{summary: $s, signal: $g}'
  else
    jq -n -c --arg s "$1" '{summary: $s}'
  fi
}

has_upstream() { git rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; }
ahead_count() { git rev-list --count '@{u}..HEAD' 2>/dev/null || echo 1; }

# Nothing changed and nothing committed but unpushed: no network.
# (-z output has NUL bytes, which $( ) drops: it goes through a file.)
STATUS_FILE=$(mktemp "${TMPDIR:-/tmp}/memory-push.XXXXXX") || fail "memory-push: cannot make a temp file"
trap 'rm -f "$STATUS_FILE"' EXIT
git status --porcelain -z --untracked-files=all > "$STATUS_FILE" || fail "git status failed in $DIR"
if [ ! -s "$STATUS_FILE" ]; then
  if has_upstream && [ "$(ahead_count)" = "0" ]; then
    done_json "nothing to push"
    exit 0
  fi
fi

# A changed memory's home paths as ~/…: every Mac reads the same files, and the
# home folder differs per Mac. Only changed .md files, as before.
HOME_SLASH="${HOME%/}/"
if [ "$HOME_SLASH" != "/" ]; then
  SKIP_NEXT=0
  while IFS= read -r -d '' entry; do
    if [ "$SKIP_NEXT" = "1" ]; then SKIP_NEXT=0; continue; fi # a rename's old path
    code="${entry:0:2}"
    rel="${entry:3}"
    case "$code" in *R*|*C*) SKIP_NEXT=1 ;; esac
    case "$rel" in *.md) ;; *) continue ;; esac
    [ -f "$DIR/$rel" ] || continue
    if grep -qF -- "$HOME_SLASH" "$DIR/$rel" 2>/dev/null; then
      H="$HOME_SLASH" perl -pi -e 's/\Q$ENV{H}\E/~\//g' "$DIR/$rel" || fail "memory-push: cannot rewrite home paths in $rel"
    fi
  done < "$STATUS_FILE"
fi

COMMITTED=0
if [ -s "$STATUS_FILE" ]; then
  git add -A || fail "git add failed in $DIR"
  COMMITTED=$(git diff --cached --name-only | grep -c . || true)
  if [ "$COMMITTED" -gt 0 ]; then
    OUT=$(git commit -q -m "memory: $LABEL, $COMMITTED file(s)" 2>&1) || fail "git commit: $OUT"
  fi
fi

if has_upstream; then
  HAS_UP=1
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
  AHEAD=$(ahead_count)
else
  HAS_UP=0
  AHEAD=1
fi

if [ "$AHEAD" != "0" ]; then
  if [ "$HAS_UP" = "1" ]; then
    OUT=$(git push -q 2>&1) || fail "git push: $(printf '%s' "$OUT" | grep . | tail -n 3 | tr '\n' ' ' | cut -c1-300)"
  else
    OUT=$(git push -q -u origin HEAD 2>&1) || fail "git push: $(printf '%s' "$OUT" | grep . | tail -n 3 | tr '\n' ' ' | cut -c1-300)"
  fi
fi

HEAD_ID=$(git rev-parse HEAD) || fail "git rev-parse HEAD failed"
if [ "$COMMITTED" -gt 0 ]; then
  done_json "pushed $COMMITTED file(s)" "$HEAD_ID"
elif [ "$AHEAD" != "0" ]; then
  done_json "pushed earlier commits" "$HEAD_ID"
else
  done_json "nothing to push"
fi
