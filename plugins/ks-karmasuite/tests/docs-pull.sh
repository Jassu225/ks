#!/bin/bash
# Tests of scripts/docs-pull.sh against throwaway repos in a temp folder: behind
# and clean (pulls), already current, untracked file (pulls), changed tracked
# file (skips), another branch (skips), diverged (fails, nothing changed),
# unreachable remote (fails), no clone (skips), no knowledge.path (skips),
# input not JSON (fails). Prints "ok" or the failures.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JOB="$ROOT/scripts/docs-pull.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/docs-pull-test.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
FAILS=""
g() { git -C "$1" "${@:2}" >/dev/null 2>&1; }
run() { printf '{"project":{"config":{"knowledge":{"path":"%s"}}}}' "$1" | "$JOB" 2>"$T/err"; }
expect() { # name, want exit, want summary (prefix), got output, got exit
  local s; s=$(printf '%s' "$4" | tail -n 1 | jq -r '.summary // empty' 2>/dev/null)
  [ "$5" = "$2" ] && case "$s" in "$3"*) true ;; *) false ;; esac \
    || FAILS="$FAILS
$1: exit $5, summary '$s', stderr '$(cat "$T/err")'"
}
commit() { echo "$2" >"$1/$2"; g "$1" add "$2"; g "$1" commit -m "$2"; }

git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/other" 2>/dev/null; g "$T/other" checkout -b main
commit "$T/other" a; g "$T/other" push origin main
git clone -q "$T/origin.git" "$T/docs" 2>/dev/null

commit "$T/other" b; g "$T/other" push origin main
OUT=$(run "$T/docs"); expect "behind and clean" 0 "pulled to $(git -C "$T/other" rev-parse --short HEAD)" "$OUT" $?
OUT=$(run "$T/docs"); expect "already current" 0 "already current" "$OUT" $?

echo new >"$T/docs/draft.md"; commit "$T/other" c; g "$T/other" push origin main
OUT=$(run "$T/docs"); expect "untracked file" 0 "pulled to" "$OUT" $?
rm "$T/docs/draft.md"

echo changed >>"$T/docs/a"; commit "$T/other" d; g "$T/other" push origin main
H=$(git -C "$T/docs" rev-parse HEAD)
OUT=$(run "$T/docs"); expect "changed tracked file" 0 "skipped: uncommitted" "$OUT" $?
[ "$(git -C "$T/docs" rev-parse HEAD)" = "$H" ] || FAILS="$FAILS
changed tracked file: HEAD moved"
g "$T/docs" checkout -- a

g "$T/docs" checkout -b review
OUT=$(run "$T/docs"); expect "another branch" 0 "skipped: on review" "$OUT" $?
g "$T/docs" checkout main

commit "$T/docs" local; commit "$T/other" e; g "$T/other" push origin main
H=$(git -C "$T/docs" rev-parse HEAD)
OUT=$(run "$T/docs"); expect "diverged" 1 "" "$OUT" $?
[ "$(git -C "$T/docs" rev-parse HEAD)" = "$H" ] && [ -z "$(git -C "$T/docs" status --porcelain)" ] || FAILS="$FAILS
diverged: the clone changed"
g "$T/docs" reset -q --hard origin/main

g "$T/docs" remote set-url origin "$T/missing.git"
OUT=$(run "$T/docs"); expect "unreachable remote" 1 "" "$OUT" $?

OUT=$(run "$T/nowhere"); expect "no clone" 0 "skipped: no clone" "$OUT" $?
OUT=$(printf '{"project":{"config":{}}}' | "$JOB" 2>"$T/err"); expect "no knowledge.path" 0 "skipped: no documentation path" "$OUT" $?
OUT=$(printf 'not json' | "$JOB" 2>"$T/err"); expect "input not JSON" 1 "" "$OUT" $?

if [ -z "$FAILS" ]; then echo ok; else echo "$FAILS" | sed '/^$/d'; exit 1; fi
