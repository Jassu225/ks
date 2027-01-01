#!/bin/bash
# Job `docs-pull` of ks-karmasuite (keel-plugin.json): keeps the knowledge base
# clone (the profile's knowledge.path, ~/git/ks-docs) current on this Mac with
# `git pull --ff-only origin main`.
#
# Gets the keel job input (one JSON object) on stdin; the folder is
# project.config.knowledge.path (`~/` expanded). Pulls only when the clone is on
# main and no tracked file is changed (untracked files are left alone; git
# refuses a pull that would overwrite one). Otherwise, with no knowledge.path
# set, or with no clone on this Mac, exit 0 with a summary saying why it
# skipped; job input that is not JSON is a failure. Never commits, pushes,
# stashes, rebases or resets. Last line of stdout: {"summary": …}. A failure:
# the reason on stderr, exit 1. Bash 3.2.
set -u
export GIT_TERMINAL_PROMPT=0

INPUT=$(cat)
fail() { echo "docs-pull: $1" >&2; exit 1; }
done_() { jq -n -c --arg s "$1" '{summary: $s}'; exit 0; }

command -v jq >/dev/null 2>&1 || { echo "docs-pull: jq is not installed" >&2; exit 1; }
printf '%s' "$INPUT" | jq -e 'type == "object"' >/dev/null 2>&1 || fail "the job input on stdin is not a JSON object"
DIR=$(printf '%s' "$INPUT" | jq -r '.project.config.knowledge.path // empty')
[ -n "$DIR" ] || done_ "skipped: no documentation path set (knowledge.path)"
case "$DIR" in
  "~") DIR="$HOME" ;;
  "~/"*) DIR="$HOME/${DIR#"~/"}" ;;
  '$HOME/'*) DIR="$HOME/${DIR#'$HOME/'}" ;;
  '${HOME}/'*) DIR="$HOME/${DIR#'${HOME}/'}" ;;
esac
[ -e "$DIR/.git" ] || done_ "skipped: no clone at $DIR on this Mac"
cd "$DIR" || fail "cannot enter $DIR"

BRANCH=$(git symbolic-ref -q --short HEAD 2>/dev/null)
[ "$BRANCH" = main ] || done_ "skipped: on ${BRANCH:-a detached HEAD}, not main"
[ -z "$(git status --porcelain --untracked-files=no 2>/dev/null)" ] \
  || done_ "skipped: uncommitted changes in $DIR"

BEFORE=$(git rev-parse HEAD) || fail "git rev-parse HEAD failed"
if ! OUT=$(git pull -q --ff-only --no-rebase origin main 2>&1); then
  fail "git pull: $(printf '%s' "$OUT" | grep . | tail -n 3 | tr '\n' ' ' | cut -c1-300)"
fi
AFTER=$(git rev-parse HEAD) || fail "git rev-parse HEAD failed"
[ "$BEFORE" = "$AFTER" ] && done_ "already current"
done_ "pulled to $(git rev-parse --short HEAD)"
