#!/bin/bash
# ks-update: bring KarmaSuite's plugins (ks-suite, ks-karmasuite, from
# marketplace karmasuite) up to date in the KarmaSuite checkout AND in every
# one of its worktrees.
#
# Why the worktrees need it. Claude Code writes a worktree's own local install
# record (in ~/.claude/plugins/installed_plugins.json) once, at the first
# session there, at that day's version, and nothing moves it afterwards:
#   - `claude plugin update --scope local` run in a worktree updates the main
#     checkout's record (it takes the first local record, whatever the cwd);
#   - `claude plugin uninstall` in a worktree acts on the main checkout's
#     settings;
#   - auto-update skips these records.
# So a worktree keeps loading an old copy. This does what `claude plugin
# update` would do if it could reach those records: the same version,
# installPath and gitCommitSha as the checkout's record, lastUpdated now,
# `auto` on. The plugin cache keeps every version, so a session still running
# the old copy goes on working until it reloads. (Keel's own plugins get the
# same from `keel-setup update`; this is KarmaSuite's copy of that logic.)
#
# Steps:
#   1. in the main checkout: `claude plugin marketplace update karmasuite`,
#      then `claude plugin update <p>@karmasuite --scope local` for each plugin;
#   2. a timestamped backup of installed_plugins.json;
#   3. every local record of those plugins whose projectPath is a linked
#      worktree of that checkout (and still exists) is set level with the
#      checkout's record; written to a temp file beside it, then moved into
#      place;
#   4. prints what changed: plugin, folder, from -> to.
#
# It writes ~/.claude/plugins, which the agents' sandbox blocks: the user runs
# it (`! ks-update` in a session, or in a terminal), from the checkout or any
# of its worktrees. Sessions pick the new copy up on /reload-plugins or a
# restart.
#
# Usage: ks-update [--check] [--checkout <dir>]
#        ks-update --self-test
#   --check     report only: what is installed where, and what would change
#   --checkout  the KarmaSuite checkout (default: the git checkout of the cwd)

set -uo pipefail

MARKETPLACE=karmasuite
PLUGINS=(ks-suite ks-karmasuite)

plugins_dir() { printf '%s' "${KS_UPDATE_PLUGINS_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins}"; }
ip_file() { printf '%s/installed_plugins.json' "$(plugins_dir)"; }
say() { printf '%s\n' "$*"; }
die() { printf 'ks-update: %s\n' "$*" >&2; exit 1; }

# The main checkout of the git checkout or worktree at $1.
main_of() {
  local common
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  (cd "$(dirname "$common")" && pwd -P)
}

# Local records of <plugin>, one JSON object per line.
records() {
  jq -c --arg id "$1@$MARKETPLACE" '.plugins[$id] // empty | if type == "array" then .[] else . end
    | objects | select(.scope == "local")' "$(ip_file)" 2>/dev/null
}

# The checkout's own record of <plugin> (projectPath == main), or nothing.
checkout_record() { # plugin main
  records "$1" | jq -c --arg m "$2" 'select(((.projectPath // "") | rtrimstr("/")) == $m)' | head -1
}

# projectPaths of <plugin>'s local records that are linked worktrees of <main>.
worktree_paths() { # plugin main
  local pp
  while IFS= read -r pp; do
    pp="${pp%/}"
    [ -n "$pp" ] && [ -d "$pp" ] || continue
    [ "$(cd "$pp" && pwd -P)" = "$2" ] && continue
    [ "$(main_of "$pp")" = "$2" ] && printf '%s\n' "$pp"
  done < <(records "$1" | jq -r '.projectPath // empty')
}

# Set every given worktree's record of <plugin> level with <main>'s.
align() { # plugin main worktree...
  local p="$1" m="$2" f tmp now
  shift 2
  f="$(ip_file)"
  tmp="$f.ks-update.$$"
  now="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
  if jq --arg id "$p@$MARKETPLACE" --arg m "$m" --arg now "$now" --args '
      def pp: (.projectPath // "") | rtrimstr("/");
      $ARGS.positional as $wts
      | ([.plugins[$id][]? | select(.scope == "local" and pp == $m)] | first) as $c
      | if $c == null then error("no checkout record") else . end
      | .plugins[$id] |= map(if .scope == "local" and (pp as $x | $wts | index([$x]))
          then . + {version: $c.version, installPath: $c.installPath, gitCommitSha: $c.gitCommitSha,
                    lastUpdated: $now, auto: true}
          else . end)' "$@" <"$f" >"$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv -f "$tmp" "$f"
  else
    rm -f "$tmp"
    return 1
  fi
}

# The newest version the marketplace's copy offers for <plugin>, or "?".
marketplace_version() {
  local loc
  loc="$(jq -r --arg m "$MARKETPLACE" '.[$m].installLocation // empty' "$(plugins_dir)/known_marketplaces.json" 2>/dev/null)"
  jq -r '.version // "?"' "$loc/plugins/$1/.claude-plugin/plugin.json" 2>/dev/null || printf '?'
}

run() {
  local check=0 dir="$PWD" claude_calls=1 main p c cv wt wv changed=0 rc=0 wts
  while [ $# -gt 0 ]; do
    case "$1" in
      --check) check=1 ;;
      --checkout) shift; dir="${1:-}" ;;
      --no-claude) claude_calls=0 ;;  # self-test only
      *) die "unknown argument: $1 (usage: ks-update [--check] [--checkout <dir>] | --self-test)" ;;
    esac
    shift
  done
  command -v jq >/dev/null || die "needs jq"
  [ -f "$(ip_file)" ] || die "no $(ip_file)"
  main="$(main_of "$dir")" || die "$dir is not in a git checkout (pass --checkout <KarmaSuite checkout>)"
  [ -n "$(checkout_record ks-karmasuite "$main")" ] ||
    die "$main has no local install of ks-karmasuite@$MARKETPLACE: not the KarmaSuite checkout?"
  say "KarmaSuite checkout: $main"

  # 1. the checkout itself
  if [ $check = 0 ] && [ $claude_calls = 1 ]; then
    command -v claude >/dev/null || die "needs the claude CLI"
    (cd "$main" && claude plugin marketplace update "$MARKETPLACE") >/dev/null 2>&1 ||
      { say "WARN marketplace $MARKETPLACE not refreshed (offline?): using its current copy"; rc=1; }
    for p in "${PLUGINS[@]}"; do
      [ -n "$(checkout_record "$p" "$main")" ] || continue
      cv="$(checkout_record "$p" "$main" | jq -r '.version // "?"')"
      if (cd "$main" && claude plugin update "$p@$MARKETPLACE" --scope local) >/dev/null 2>&1; then
        wv="$(checkout_record "$p" "$main" | jq -r '.version // "?"')"
        [ "$cv" != "$wv" ] && { say "updated $p  checkout  $cv -> $wv"; changed=1; }
      else
        say "ERR  claude plugin update $p@$MARKETPLACE --scope local failed in $main"; rc=1
      fi
    done
  fi

  # 2. backup, once, before the first write
  local backed_up=0
  # 3. the worktrees
  for p in "${PLUGINS[@]}"; do
    c="$(checkout_record "$p" "$main")"
    [ -n "$c" ] || { say "skip $p: not installed in the checkout"; continue; }
    cv="$(jq -r '.version // "?"' <<<"$c")"
    if [ $check = 1 ]; then
      say "$p  checkout  $cv  (marketplace: $(marketplace_version "$p"))"
    fi
    [ -d "$(jq -r '.installPath // ""' <<<"$c")" ] || { say "ERR  $p: the checkout's install folder is missing"; rc=1; continue; }
    wts=()
    while IFS= read -r wt; do
      wv="$(records "$p" | jq -r --arg w "$wt" 'select(((.projectPath // "") | rtrimstr("/")) == $w) | .version // "?"' | head -1)"
      if [ "$wv" = "$cv" ] && [ "$(records "$p" | jq -r --arg w "$wt" 'select(((.projectPath // "") | rtrimstr("/")) == $w) | .installPath' | head -1)" = "$(jq -r .installPath <<<"$c")" ]; then
        [ $check = 1 ] && say "$p  $wt  $wv  (current)"
        continue
      fi
      say "$p  $wt  $wv -> $cv$([ $check = 1 ] && printf '  (would update)')"
      wts+=("$wt")
    done < <(worktree_paths "$p" "$main")
    [ ${#wts[@]} -gt 0 ] && [ $check = 0 ] || continue
    if [ $backed_up = 0 ]; then
      cp -p "$(ip_file)" "$(ip_file).bak-ks-update-$(date -u +%Y%m%dT%H%M%SZ)" || die "can't back up $(ip_file)"
      backed_up=1
    fi
    if align "$p" "$main" "${wts[@]}"; then changed=1
    else say "ERR  $p: worktree records not written"; rc=1; fi
  done

  if [ $check = 0 ]; then
    if [ $changed = 1 ]; then say "Done. Run /reload-plugins (or restart) in each open KarmaSuite session."
    else say "Everything is current."; fi
  fi
  return $rc
}

self_test() {
  local t main wt gone f
  t="$(mktemp -d "${TMPDIR:-/tmp}/ks-update-test.XXXXXX")" || { say "self-test: no temp folder"; return 1; }
  trap 'rm -rf "$t"' RETURN
  main="$t/karmasuite"; wt="$t/wt/kar-1"; gone="$t/wt/kar-gone"
  git init -q "$main" && git -C "$main" commit -q --allow-empty -m init &&
    git -C "$main" worktree add -q "$wt" -b kar-1 || { say "self-test: git setup failed"; return 1; }
  main="$(cd "$main" && pwd -P)"; wt="$(cd "$wt" && pwd -P)"
  mkdir -p "$t/plugins/cache/karmasuite/ks-karmasuite/0.5.0" "$t/plugins/cache/karmasuite/ks-suite/1.3.0"
  f="$t/plugins/installed_plugins.json"
  jq -n --arg m "$main" --arg w "$wt" --arg g "$gone" --arg c "$t/plugins/cache/karmasuite" '{version: 2, plugins: {
    "ks-karmasuite@karmasuite": [
      {scope: "local", projectPath: $m, installPath: "\($c)/ks-karmasuite/0.5.0", version: "0.5.0", gitCommitSha: "new", auto: true},
      {scope: "local", projectPath: $w, installPath: "\($c)/ks-karmasuite/0.1.2", version: "0.1.2", gitCommitSha: "old"},
      {scope: "local", projectPath: $g, installPath: "\($c)/ks-karmasuite/0.1.2", version: "0.1.2", gitCommitSha: "old"},
      {scope: "local", projectPath: "/elsewhere", installPath: "x", version: "0.0.1"}],
    "ks-suite@karmasuite": [
      {scope: "local", projectPath: $m, installPath: "\($c)/ks-suite/1.3.0", version: "1.3.0", gitCommitSha: "s"},
      {scope: "local", projectPath: "\($w)/", installPath: "\($c)/ks-suite/1.3.0", version: "1.3.0", gitCommitSha: "s"}],
    "keel@keel": [{scope: "local", projectPath: $w, version: "1.0.0"}]}}' >"$f"
  local out before
  before="$(shasum "$f")"
  out="$(KS_UPDATE_PLUGINS_DIR="$t/plugins" run --check --checkout "$wt")" || { say "$out"; say "self-test: --check failed"; return 1; }
  grep -q "would update" <<<"$out" || { say "$out"; say "self-test: --check output wrong"; return 1; }
  [ "$(shasum "$f")" = "$before" ] || { say "self-test: --check changed the file"; return 1; }
  [ -z "$(ls "$t/plugins" | grep bak-ks-update)" ] || { say "self-test: --check wrote a backup"; return 1; }
  out="$(KS_UPDATE_PLUGINS_DIR="$t/plugins" run --no-claude --checkout "$wt")" || { say "$out"; say "self-test: run failed"; return 1; }
  jq -e --arg w "$wt" --arg g "$gone" '
    (.plugins["ks-karmasuite@karmasuite"] | map(select(.projectPath == $w))[0]
      | .version == "0.5.0" and .gitCommitSha == "new" and .auto == true and (.installPath | endswith("/0.5.0")))
    and (.plugins["ks-karmasuite@karmasuite"] | map(select(.projectPath == $g))[0].version == "0.1.2")
    and (.plugins["ks-karmasuite@karmasuite"] | map(select(.projectPath == "/elsewhere"))[0].version == "0.0.1")
    and (.plugins["keel@keel"][0].version == "1.0.0")' "$f" >/dev/null ||
    { say "$out"; jq . "$f"; say "self-test: records not aligned as expected"; return 1; }
  ls "$t/plugins" | grep -q bak-ks-update || { say "self-test: no backup"; return 1; }
  out="$(KS_UPDATE_PLUGINS_DIR="$t/plugins" run --no-claude --checkout "$main")"
  grep -q "Everything is current" <<<"$out" || { say "$out"; say "self-test: second run not idempotent"; return 1; }
  say "ks-update self-test: ok"
}

if [ "${1:-}" = "--self-test" ]; then self_test; else run "$@"; fi
