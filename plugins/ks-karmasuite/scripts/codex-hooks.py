#!/usr/bin/env python3
"""ks-codex-hooks: puts ks-karmasuite's Codex hooks into the person's own Codex
hooks file, once per Mac, and checks that they are there and approved.

  ks-codex-hooks install   copy the launcher to ~/.local/bin/ks-codex-hook and
                           append the entries to ~/.codex/hooks.json
  ks-codex-hooks check     exit 0 when the launcher is current, every entry is
                           present, approved and on, and `keel root` finds the
                           plugin; else the problems, exit 1
  ks-codex-hooks remove    take the entries out (the launcher stays)

Why: Codex asks to approve a plugin's own hooks again after any change to the
plugin. An entry in the person's hooks file is approved by its own text and
place (measured, Codex 0.179.0), so it stays approved across releases; the
launcher finds the plugin's current folder at each run (scripts/codex-launcher.sh).
The trade-off: after the one approval, a release's changed guard code runs
without Codex asking again.

Rules, all measured:
- Entries are appended at the end of their event's list, never inserted: an
  entry's approval is tied to its place (<file>:<event>:<group>:<handler>), so
  one put before another takes that one's approval away. Nothing else in the
  file is changed or reordered. `remove` warns when entries follow ours.
- An unapproved or changed entry is skipped silently, even with
  "onFailure": "block": hence `check`, which Keel can run before it starts a
  Codex session. Approval is only ever given by the person in Codex (/hooks);
  nothing here writes it.
- It writes ~/.codex and ~/.local/bin, which the agents' sandbox blocks, so the
  person runs it (`! ks-codex-hooks install`).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser("~")
CODEX_HOME = os.environ.get("CODEX_HOME") or os.path.join(HOME, ".codex")
HOOKS_FILE = os.path.join(CODEX_HOME, "hooks.json")
LAUNCHER_SRC = os.path.join(HERE, "codex-launcher.sh")
LAUNCHER = os.path.join(HOME, ".local", "bin", "ks-codex-hook")
ID = "ks-karmasuite@karmasuite"

# Every event scripts/codex-hook.sh handles. Changing an entry's text (command,
# matcher, timeout, onFailure) makes Codex ask again on every Mac: leave them be.
ENTRIES = [
    ("PreToolUse", "pre_tool_use", {
        "matcher": "Bash",
        "hooks": [{
            "type": "command",
            "command": '"$HOME/.local/bin/ks-codex-hook" %s pre-tool-use' % ID,
            "timeout": 10,
            "onFailure": "block",
        }],
    }),
]


def command_of(group):
    return group["hooks"][0]["command"]


def load_hooks():
    """The hooks file's data, or a fresh one when there is none; exits on a broken file."""
    if not os.path.exists(HOOKS_FILE):
        return {"hooks": {}}, False
    try:
        with open(HOOKS_FILE) as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        sys.exit("ks-codex-hooks: %s can't be read (%s); fix it by hand first" % (HOOKS_FILE, e))
    if not isinstance(data, dict) or not isinstance(data.get("hooks", {}), dict):
        sys.exit("ks-codex-hooks: %s has no \"hooks\" object; fix it by hand first" % HOOKS_FILE)
    data.setdefault("hooks", {})
    return data, True


def find(data, event, command):
    """(index, group) of the group in the event's list that runs this command, or (None, None)."""
    for i, g in enumerate(data["hooks"].get(event) or []):
        if isinstance(g, dict) and any(isinstance(h, dict) and h.get("command") == command for h in g.get("hooks") or []):
            return i, g
    return None, None


def write_atomic(path, text, mode=None):
    d = os.path.dirname(path)
    os.makedirs(d, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".ks-codex-hooks.")
    with os.fdopen(fd, "w") as f:
        f.write(text)
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, path)


def save_hooks(data, existed):
    if existed:
        backup = "%s.bak-ks-codex-hooks-%s" % (HOOKS_FILE, time.strftime("%Y%m%d-%H%M%S"))
        shutil.copy2(HOOKS_FILE, backup)
        print("backed up %s to %s" % (HOOKS_FILE, backup))
    write_atomic(HOOKS_FILE, json.dumps(data, indent=2) + "\n")


def read(path):
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return None


def install():
    if not os.path.isdir(CODEX_HOME):
        sys.exit("ks-codex-hooks: %s doesn't exist: Codex isn't set up on this Mac" % CODEX_HOME)
    src = read(LAUNCHER_SRC)
    if src is None:
        sys.exit("ks-codex-hooks: %s is missing" % LAUNCHER_SRC)
    if read(LAUNCHER) != src or not os.access(LAUNCHER, os.X_OK):
        write_atomic(LAUNCHER, src.decode(), 0o755)
        print("launcher: wrote %s" % LAUNCHER)
    else:
        print("launcher: %s is current" % LAUNCHER)

    data, existed = load_hooks()
    added, differ = [], []
    for event, _, group in ENTRIES:
        i, g = find(data, event, command_of(group))
        if g is None:
            data["hooks"].setdefault(event, []).append(group)
            added.append(event)
        elif g != group:
            differ.append("%s entry %d runs %s but isn't the same as this version's" % (event, i, command_of(group)))
    if differ:
        print("\n".join("left as it is: " + d for d in differ), file=sys.stderr)
        sys.exit("ks-codex-hooks: nothing written to %s; remove those entries by hand (or `ks-codex-hooks remove`), then install again" % HOOKS_FILE)
    if added:
        save_hooks(data, existed)
        print("hooks: appended %s to %s" % (", ".join(added), HOOKS_FILE))
        print("Next: in Codex, open /hooks and approve the ks-codex-hook entries, then run `ks-codex-hooks check`.")
    else:
        print("hooks: %s already has every entry" % HOOKS_FILE)


def remove():
    data, existed = load_hooks()
    if not existed:
        print("hooks: %s doesn't exist" % HOOKS_FILE)
        return
    removed, shifted = [], []
    for event, _, group in ENTRIES:
        i, g = find(data, event, command_of(group))
        if g is None:
            continue
        lst = data["hooks"][event]
        if i < len(lst) - 1:
            shifted.append(event)
        del lst[i]
        if not lst:
            del data["hooks"][event]
        removed.append(event)
    if not removed:
        print("hooks: no ks-codex-hook entry in %s" % HOOKS_FILE)
        return
    save_hooks(data, existed)
    print("hooks: removed %s from %s" % (", ".join(removed), HOOKS_FILE))
    if shifted:
        print("Entries after ours in %s moved up one place, so Codex asks to approve them again (/hooks)." % ", ".join(shifted))


def hooks_list():
    """Codex's own view of the hooks (`codex app-server`, hooks/list): (hooks, warnings) or raises."""
    exe = shutil.which("codex")
    if not exe:
        raise RuntimeError("codex is not on PATH")
    p = subprocess.Popen([exe, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True, cwd=HOME)
    try:
        for msg in ({"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "ks-codex-hooks", "version": "1"}}},
                    {"id": 2, "method": "hooks/list", "params": {"cwds": [HOME]}}):
            p.stdin.write(json.dumps(msg) + "\n")
        p.stdin.flush()
        deadline = time.time() + 20
        while time.time() < deadline:
            line = p.stdout.readline()
            if not line:
                break
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if msg.get("id") == 2:
                if "error" in msg:
                    raise RuntimeError("hooks/list: %s" % msg["error"].get("message", msg["error"]))
                hooks, warnings = [], []
                for d in msg.get("result", {}).get("data", []):
                    hooks += d.get("hooks", [])
                    warnings += d.get("warnings", []) + d.get("errors", [])
                return hooks, warnings
        raise RuntimeError("codex app-server gave no hooks/list answer")
    finally:
        try:
            p.stdin.close()
            p.wait(timeout=5)
        except Exception:
            p.kill()


def check():
    problems = []
    src = read(LAUNCHER_SRC)
    have = read(LAUNCHER)
    if have is None:
        problems.append("the launcher %s is missing: every Codex shell call is refused; run `ks-codex-hooks install`" % LAUNCHER)
    elif not os.access(LAUNCHER, os.X_OK):
        problems.append("the launcher %s isn't executable: every Codex shell call is refused; run `ks-codex-hooks install`" % LAUNCHER)
    elif have != src:
        problems.append("the launcher %s is older than this version's; run `ks-codex-hooks install`" % LAUNCHER)

    data, _ = load_hooks()
    for event, _, group in ENTRIES:
        i, g = find(data, event, command_of(group))
        if g is None:
            problems.append("%s has no %s entry for ks-codex-hook; run `ks-codex-hooks install`" % (HOOKS_FILE, event))
        elif g != group:
            problems.append("%s entry %d isn't this version's; `ks-codex-hooks remove`, then install" % (event, i))

    if not problems:
        try:
            hooks, warnings = hooks_list()
        except (OSError, RuntimeError) as e:
            problems.append("can't ask Codex whether the entries are approved: %s" % e)
        else:
            notes = ["Codex: %s" % (w.get("message", w) if isinstance(w, dict) else w) for w in warnings]
            before = len(problems)
            for event, snake, group in ENTRIES:
                here = os.path.realpath(HOOKS_FILE)
                mine = [h for h in hooks if h.get("command") == command_of(group)
                        and ":%s:" % snake in h.get("key", "")
                        and os.path.realpath(h["key"].split(":%s:" % snake)[0]) == here]
                if not mine:
                    problems.append("Codex doesn't list the %s entry (a warning above may say why)" % event)
                    continue
                h = mine[0]
                if h.get("trustStatus") != "trusted":
                    problems.append("the %s entry is %s in Codex: open /hooks in Codex and approve it" % (event, h.get("trustStatus")))
                if h.get("enabled") is False:
                    problems.append("the %s entry is switched off in Codex: switch it on in /hooks" % event)
            # Codex's warnings (a hooks file it couldn't load, an entry it dropped)
            # are why when ours is missing; beside a working entry of ours they are
            # someone else's, and only shown.
            if len(problems) > before:
                problems += notes
            elif notes:
                print("\n".join(notes + ["(not about ks-codex-hook's entry)"]), file=sys.stderr)

    keel = shutil.which("keel") or os.path.join(HOME, ".local", "bin", "keel")
    try:
        root = subprocess.run([keel, "root", "ks-karmasuite"], capture_output=True, text=True, timeout=20).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        root = ""
    if not root or not os.access(os.path.join(root, "scripts", "codex-hook.sh"), os.X_OK):
        problems.append("`keel root ks-karmasuite` gives no folder with scripts/codex-hook.sh: the launcher refuses every shell call where ks-karmasuite is on")

    if problems:
        print("\n".join(problems), file=sys.stderr)
        sys.exit(1)
    print("ok: ks-karmasuite's Codex hooks are in %s, approved and on; launcher current" % HOOKS_FILE)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "install":
        install()
    elif cmd == "check":
        check()
    elif cmd == "remove":
        remove()
    else:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
