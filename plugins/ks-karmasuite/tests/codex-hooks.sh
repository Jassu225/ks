#!/bin/bash
# Tests of the Codex hook launcher (scripts/codex-launcher.sh) and of
# `ks-codex-hooks install | remove` (scripts/codex-hooks.py), in a throwaway
# HOME with a stand-in `keel`; no Codex is run. Prints "ok" or the failures.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/codex-hooks-test.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
FAILS=""
fail() { FAILS="$FAILS
$1"; }
eq() { [ "$2" = "$3" ] || fail "$1: got '$2', want '$3'"; }

export HOME="$T/home" CODEX_HOME="$T/home/.codex"
mkdir -p "$CODEX_HOME" "$T/bin" "$T/wt/app/src" "$T/elsewhere"
KEEL_ROOT="$ROOT"
cat >"$T/bin/keel" <<EOF
#!/bin/bash
[ "\$1 \$2" = "root ks-karmasuite" ] && [ -n "\$(cat "$T/keel-root" 2>/dev/null)" ] && { cat "$T/keel-root"; exit 0; }
exit 1
EOF
chmod +x "$T/bin/keel"
echo "$KEEL_ROOT" >"$T/keel-root"
export PATH="$T/bin:$PATH"

L="$ROOT/scripts/codex-launcher.sh"
ID=ks-karmasuite@karmasuite
input() { # cwd, command
  jq -n -c --arg c "$1" --arg cmd "$2" '{session_id:"s",turn_id:"t",cwd:$c,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$cmd}}'
}
decision() { printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null; }
REMOTE='psql "postgresql://u:p@db.example.com/x" -c "select 1"'

# Off: no config anywhere.
OUT=$(input "$T/elsewhere" "$REMOTE" | "$L" $ID pre-tool-use); eq "off, no config: exit" $? 0; eq "off, no config: output" "$OUT" ""

# On in the worktree's .codex/config.toml, from a subfolder.
mkdir -p "$T/wt/.codex"
printf '[features]\nx = true\n\n[plugins."ks-karmasuite@karmasuite"]\nenabled = true\n' >"$T/wt/.codex/config.toml"
OUT=$(input "$T/wt/app/src" "$REMOTE" | "$L" $ID pre-tool-use); eq "on: remote psql" "$(decision "$OUT")" deny
case "$OUT" in *example.com*) ;; *) fail "on: reason names the host: $OUT" ;; esac
case "$OUT" in *u:p@*) fail "on: reason leaks the connection string: $OUT" ;; esac
OUT=$(input "$T/wt/app/src" "ls -la" | "$L" $ID pre-tool-use); eq "on: not psql: exit" $? 0; eq "on: not psql: output" "$OUT" ""
OUT=$(input "$T/wt" "psql -h localhost -c 'select 1'" | "$L" $ID pre-tool-use); eq "on: local psql" "$OUT" ""

# Off in the worktree wins over on for the person; on for the person alone counts.
printf '[plugins."ks-karmasuite@karmasuite"]\nenabled = true\n' >"$CODEX_HOME/config.toml"
printf '[plugins."ks-karmasuite@karmasuite"]\nenabled = false # off here\n' >"$T/wt/.codex/config.toml"
OUT=$(input "$T/wt/app" "$REMOTE" | "$L" $ID pre-tool-use); eq "off in worktree, on for the person" "$OUT" ""
OUT=$(input "$T/elsewhere" "$REMOTE" | "$L" $ID pre-tool-use); eq "on for the person" "$(decision "$OUT")" deny
printf '[plugins."other@m"]\nenabled = true\n' >"$CODEX_HOME/config.toml"
OUT=$(input "$T/elsewhere" "$REMOTE" | "$L" $ID pre-tool-use); eq "another plugin on" "$OUT" ""
# The person's own ~/.codex/config.toml is not read as a worktree's when the folder is HOME.
OUT=$(input "$HOME" "$REMOTE" | "$L" $ID pre-tool-use); eq "HOME folder, off" "$OUT" ""

# On, but the plugin's folder can't be found: refused, even for a command without psql.
printf '[plugins."ks-karmasuite@karmasuite"]\nenabled = true\n' >"$T/wt/.codex/config.toml"
: >"$T/keel-root"
OUT=$(input "$T/wt" "ls" | "$L" $ID pre-tool-use); eq "on, no keel root" "$(decision "$OUT")" deny
echo "$T/elsewhere" >"$T/keel-root"
OUT=$(input "$T/wt" "ls" | "$L" $ID pre-tool-use); eq "on, folder without codex-hook.sh" "$(decision "$OUT")" deny
echo "$KEEL_ROOT" >"$T/keel-root"
# No cwd in the input: the process's folder.
OUT=$(cd "$T/wt/app" && printf '{"turn_id":"t","tool_name":"Bash","tool_input":{"command":"%s"}}' "psql -h db.example.com" | "$L" $ID pre-tool-use)
eq "no cwd, on by PWD" "$(decision "$OUT")" deny

# The tool call's folder (cwd, from its workdir) off, the session's ($PWD) on: guarded.
OUT=$(cd "$T/wt/app" && input "$T/elsewhere" "$REMOTE" | "$L" $ID pre-tool-use); eq "workdir elsewhere, session on" "$(decision "$OUT")" deny
OUT=$(cd "$T/elsewhere" && input "$T/wt/app" "$REMOTE" | "$L" $ID pre-tool-use); eq "session elsewhere, workdir on" "$(decision "$OUT")" deny
# Every TOML spelling of "on" counts; a broken file that names the plugin counts as on.
for form in '[plugins."ks-karmasuite@karmasuite"] # ks\nenabled = true' \
            "[plugins.'ks-karmasuite@karmasuite']\nenabled = true" \
            'plugins."ks-karmasuite@karmasuite".enabled = true' \
            '[plugins]\n"ks-karmasuite@karmasuite" = { enabled = true }' \
            '[plugins."ks-karmasuite@karmasuite"]\r\nenabled = true\r' \
            '[plugins."ks-karmasuite@karmasuite"]\nmodel = "x"' \
            '[plugins."ks-karmasuite@karmasuite"\nenabled = tru'; do
  printf "$form\n" >"$T/wt/.codex/config.toml"
  OUT=$(cd "$T/elsewhere" && input "$T/wt/app" "$REMOTE" | "$L" $ID pre-tool-use); eq "on, written as: $form" "$(decision "$OUT")" deny
done
for form in 'plugins."ks-karmasuite@karmasuite".enabled = false' '# ks-karmasuite@karmasuite is not used here'; do
  printf "$form\n" >"$T/wt/.codex/config.toml"
  OUT=$(cd "$T/elsewhere" && input "$T/wt/app" "$REMOTE" | "$L" $ID pre-tool-use); eq "off, written as: $form" "$OUT" ""
done
# A python3 without tomllib (before 3.11): the plain form still says off.
mkdir -p "$T/oldpy"; printf '#!/bin/bash\nexit 3\n' >"$T/oldpy/python3"; chmod +x "$T/oldpy/python3"
printf '[plugins."ks-karmasuite@karmasuite"]\r\nenabled = false # here\r\n' >"$T/wt/.codex/config.toml"
OUT=$(cd "$T/elsewhere" && input "$T/wt/app" "$REMOTE" | PATH="$T/oldpy:$PATH" "$L" $ID pre-tool-use); eq "old python3, plain off" "$OUT" ""
printf 'plugins."ks-karmasuite@karmasuite".enabled = false\n' >"$T/wt/.codex/config.toml"
OUT=$(cd "$T/elsewhere" && input "$T/wt/app" "$REMOTE" | PATH="$T/oldpy:$PATH" "$L" $ID pre-tool-use); R=$?
[ "$R" = 0 ] && [ -z "$OUT" ] && fail "old python3, dotted off: passed silently, want the guard to run (counts as on)"
printf '[plugins."ks-karmasuite@karmasuite"]\nenabled = true\n' >"$T/wt/.codex/config.toml"

# install / remove
H="$CODEX_HOME/hooks.json"
KEEL_CMD='"$HOME/.local/bin/keel" hook event 2>/dev/null || true'
jq -n --arg k "$KEEL_CMD" '{hooks: {
  Stop: [{hooks: [{type: "command", command: "/x/plannotator", timeout: 345600}]}, {hooks: [{type: "command", command: $k, timeout: 15}]}],
  PreToolUse: [{hooks: [{type: "command", command: $k, timeout: 15}]}]}}' >"$H"
BEFORE_PRE=$(jq -c '.hooks.PreToolUse[0]' "$H"); BEFORE_STOP=$(jq -c '.hooks.Stop' "$H")
OUT=$(python3 -I "$ROOT/scripts/codex-hooks.py" install 2>&1); eq "install: exit" $? 0
eq "install: launcher copied" "$(cmp -s "$L" "$HOME/.local/bin/ks-codex-hook" && [ -x "$HOME/.local/bin/ks-codex-hook" ] && echo yes)" yes
eq "install: Keel's entry stays first" "$(jq -c '.hooks.PreToolUse[0]' "$H")" "$BEFORE_PRE"
eq "install: other events unchanged" "$(jq -c '.hooks.Stop' "$H")" "$BEFORE_STOP"
eq "install: ours appended last" "$(jq -r '.hooks.PreToolUse | length, .[1].matcher, .[1].hooks[0].onFailure, .[1].hooks[0].command' "$H" | tr '\n' '|')" \
  '2|Bash|block|"$HOME/.local/bin/ks-codex-hook" ks-karmasuite@karmasuite pre-tool-use|'
eq "install: backup made" "$(ls "$CODEX_HOME" | grep -c '^hooks.json.bak-ks-codex-hooks-')" 1
SUM=$(cksum <"$H")
OUT=$(python3 -I "$ROOT/scripts/codex-hooks.py" install 2>&1); eq "install again: exit" $? 0
eq "install again: unchanged" "$(cksum <"$H")" "$SUM"
jq '.hooks.PreToolUse[1].hooks[0].timeout = 99' "$H" >"$T/h" && cp "$T/h" "$H"; SUM=$(cksum <"$H")
OUT=$(python3 -I "$ROOT/scripts/codex-hooks.py" install 2>&1); eq "install over a changed entry: exit" $? 1
eq "install over a changed entry: unchanged" "$(cksum <"$H")" "$SUM"
OUT=$(python3 -I "$ROOT/scripts/codex-hooks.py" remove 2>&1); eq "remove: exit" $? 0
eq "remove: only ours gone" "$(jq -c '.hooks.PreToolUse' "$H")" "[$BEFORE_PRE]"
eq "remove: other events unchanged" "$(jq -c '.hooks.Stop' "$H")" "$BEFORE_STOP"
rm -f "$H"
OUT=$(python3 -I "$ROOT/scripts/codex-hooks.py" install 2>&1); eq "install, no hooks file: exit" $? 0
eq "install, no hooks file: ours only" "$(jq -r '.hooks.PreToolUse | length' "$H")" 1
# check without codex on PATH: a problem, exit 1
OUT=$(PATH="$T/bin:/usr/bin:/bin" python3 -I "$ROOT/scripts/codex-hooks.py" check 2>&1); eq "check without codex: exit" $? 1
case "$OUT" in *"codex is not on PATH"*) ;; *) fail "check without codex: $OUT" ;; esac
rm "$HOME/.local/bin/ks-codex-hook"
OUT=$(PATH="$T/bin:/usr/bin:/bin" python3 -I "$ROOT/scripts/codex-hooks.py" check 2>&1); eq "check, launcher missing: exit" $? 1
case "$OUT" in *"launcher"*"missing"*) ;; *) fail "check, launcher missing: $OUT" ;; esac
# Every entry blocks on failure (a guard must fail closed).
ONFAIL=$(cd "$ROOT/scripts" && python3 -I -B - <<'EOF'
import importlib.util
spec = importlib.util.spec_from_file_location("codex_hooks", "codex-hooks.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
print(sorted(set(h.get("onFailure") for _, _, g in m.ENTRIES for h in g["hooks"])))
EOF
)
eq "entries block on failure" "$ONFAIL" "['block']"

if [ -z "$FAILS" ]; then echo ok; else echo "$FAILS" | sed '/^$/d'; exit 1; fi
