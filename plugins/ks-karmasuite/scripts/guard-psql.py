#!/usr/bin/env python3
"""psql guard of the ks-karmasuite plugin: the part of scripts/guard-psql.sh
that reads the command. guard-psql.sh runs it only when the Bash call has
`psql` somewhere in it.

Reads a PreToolUse hook input (JSON) on stdin. Finds every place the command
RUNS psql (not a mention: `grep psql`, a commit message) and works out which
host each one connects to:

  local (no output, no question): localhost, 127.x.x.x, ::1, a socket path,
    or no host at all (and no PGHOST naming another one);
  another host: "ask", the reason naming the host only;
  can't be told (a variable not set in the same command, a command
    substitution, a service file): "ask", saying why.

In Codex (the input has a `turn_id`, or KEEL_APP=codex) a hook can refuse but
not ask, so every "ask" is a "deny" there, telling the agent to give the user
the command to run themselves.

The reason never carries a connection string, a user or a password: only host
names and variable names.

    guard-psql.py --self-test     runs the cases at the bottom against guard-psql.sh
"""

import json
import os
import re
import sys
from urllib.parse import unquote

SEPARATORS = {";", "&", "&&", "|", "||", "|&", "(", ")", "\n", ";;"}
KEYWORDS = {"!", "{", "}", "if", "then", "else", "elif", "fi", "do", "done",
            "while", "until", "time", "case", "esac", "in", "function"}
ASSIGN = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=")
NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


class Unknown(Exception):
    """The value of a word can't be told from the command."""


# ---------------------------------------------------------------------------
# Lexer: enough of bash to find words, separators and command substitutions.
# A word is a list of parts: ("lit", text) | ("var", name) | ("cmd", text).


def lex(src):
    tokens = []  # ("word", parts) | ("sep", op)
    subs = []    # the text of every $( ) and ` ` met, to read as commands too
    heredocs = []
    i, n = 0, len(src)
    parts, lit, in_word = [], [], False
    skip_next_word = False

    def flush_lit():
        if lit:
            parts.append(("lit", "".join(lit)))
            lit.clear()

    def end_word():
        nonlocal parts, in_word, skip_next_word
        flush_lit()
        if in_word:
            if skip_next_word:
                skip_next_word = False
            else:
                tokens.append(("word", parts))
        parts, in_word = [], False

    def read_dollar(j, quoted):
        """src[j] == '$'. Returns (part or None, new index)."""
        if j + 1 < n and src[j + 1] == "(":
            depth, k = 0, j + 1
            while k < n:
                c = src[k]
                if c == "\\":
                    k += 2
                    continue
                if c == "'" and not quoted:
                    e = src.find("'", k + 1)
                    k = n if e < 0 else e + 1
                    continue
                if c == "(":
                    depth += 1
                elif c == ")":
                    depth -= 1
                    if depth == 0:
                        break
                k += 1
            inner = src[j + 2:k]
            if inner.startswith("(") and inner.endswith(")"):
                return ("lit", "0"), k + 1  # $(( arithmetic ))
            subs.append(inner)
            return ("cmd", inner), k + 1
        if j + 1 < n and src[j + 1] == "{":
            e = src.find("}", j + 2)
            if e < 0:
                return ("cmd", src[j:]), n
            inside = src[j + 2:e]
            m = NAME.match(inside)
            if m and m.end() == len(inside):
                return ("var", inside), e + 1
            if m:  # ${VAR:-x} and friends: not worked out
                return ("cmd", inside), e + 1
            return ("var", inside), e + 1
        if j + 1 < n and src[j + 1] == "'" and not quoted:  # $'...'
            e = src.find("'", j + 2)
            e = n if e < 0 else e
            return ("lit", src[j + 2:e]), e + 1
        m = NAME.match(src, j + 1)
        if m:
            return ("var", m.group(0)), m.end()
        if j + 1 < n and src[j + 1] in "0123456789@*#?$!-":
            return ("var", src[j + 1]), j + 2
        return ("lit", "$"), j + 1

    def read_backtick(j):
        k = j + 1
        while k < n and src[k] != "`":
            k += 2 if src[k] == "\\" else 1
        inner = src[j + 1:k]
        subs.append(inner)
        return ("cmd", inner), k + 1

    while i < n:
        c = src[i]
        if c == "\n":
            end_word()
            tokens.append(("sep", "\n"))
            i += 1
            # Skip the bodies of the here-documents started on that line.
            while heredocs:
                delim, strip_tabs = heredocs.pop(0)
                while i < n:
                    e = src.find("\n", i)
                    line = src[i:] if e < 0 else src[i:e]
                    i = n if e < 0 else e + 1
                    if (line.lstrip("\t") if strip_tabs else line) == delim:
                        break
            continue
        if c in " \t\r":
            end_word()
            i += 1
            continue
        if c == "\\":
            if i + 1 < n and src[i + 1] == "\n":
                i += 2
                continue
            in_word = True
            lit.append(src[i + 1] if i + 1 < n else "")
            i += 2
            continue
        if c == "#" and not in_word:
            e = src.find("\n", i)
            i = n if e < 0 else e
            continue
        if c == "'":
            in_word = True
            e = src.find("'", i + 1)
            e = n if e < 0 else e
            lit.append(src[i + 1:e])
            i = e + 1
            continue
        if c == '"':
            in_word = True
            i += 1
            while i < n and src[i] != '"':
                d = src[i]
                if d == "\\" and i + 1 < n and src[i + 1] in '"\\$`\n':
                    lit.append(src[i + 1])
                    i += 2
                elif d == "$":
                    part, i = read_dollar(i, True)
                    if part[0] == "lit":
                        lit.append(part[1])
                    else:
                        flush_lit()
                        parts.append(part)
                elif d == "`":
                    flush_lit()
                    part, i = read_backtick(i)
                    parts.append(part)
                else:
                    lit.append(d)
                    i += 1
            i += 1
            continue
        if c == "$":
            in_word = True
            part, i = read_dollar(i, False)
            if part[0] == "lit":
                lit.append(part[1])
            else:
                flush_lit()
                parts.append(part)
            continue
        if c == "`":
            in_word = True
            flush_lit()
            part, i = read_backtick(i)
            parts.append(part)
            continue
        if c in "<>":
            # A redirection: drop a leading fd number, skip the target word.
            if in_word and not parts and "".join(lit).isdigit():
                lit.clear()
                in_word = False
            else:
                end_word()
            m = re.match(r"<<<|<<-|<<|<>|<&|>>|>&|>\||<|>", src[i:])
            op = m.group(0)
            i += len(op)
            if op in ("<<", "<<-"):
                m2 = re.match(r"[ \t]*(['\"]?)([^\s'\";&|<>()]+)\1", src[i:])
                if m2:
                    heredocs.append((m2.group(2), op == "<<-"))
                    i += m2.end()
                continue
            if op in (">&", "<&"):
                m2 = re.match(r"[0-9]+-?|-", src[i:])
                if m2:
                    i += m2.end()
                    continue
            skip_next_word = True
            continue
        if c in ";&|()":
            if c == "&" and i + 1 < n and src[i + 1] == ">":  # &> file
                end_word()
                i += 2 + (1 if i + 2 < n and src[i + 2] == ">" else 0)
                skip_next_word = True
                continue
            end_word()
            op = src[i:i + 2]
            if op in ("&&", "||", ";;", "|&"):
                tokens.append(("sep", op))
                i += 2
            else:
                tokens.append(("sep", c))
                i += 1
            continue
        in_word = True
        lit.append(c)
        i += 1
    end_word()
    return tokens, subs


# ---------------------------------------------------------------------------
# Words to values


def value(parts, env):
    """The text of a word, or Unknown with a short reason."""
    out = []
    for kind, text in parts:
        if kind == "lit":
            out.append(text)
        elif kind == "var":
            if text in env:
                if env[text] is None:
                    raise Unknown(f"${text} is set from something that can't be read")
                out.append(env[text])
            else:
                raise Unknown(f"${text} is not set in the command")
        else:
            raise Unknown("part of it comes from a command substitution")
    return "".join(out)


def literal(parts):
    """The word's text with any expansion left as written (for names)."""
    return "".join(t if k == "lit" else ("$" + t if k == "var" else "$(…)")
                   for k, t in parts)


def assigned(parts, env):
    """(name, value or None) for NAME=value, else None."""
    if not parts or parts[0][0] != "lit":
        return None
    m = ASSIGN.match(parts[0][1])
    if not m:
        return None
    rest = [("lit", parts[0][1][m.end():])] + parts[1:]
    try:
        return m.group(1), value(rest, env)
    except Unknown:
        return m.group(1), None


# ---------------------------------------------------------------------------
# Hosts


def is_local(host):
    h = host.strip().lower()
    if h in ("", "localhost", "::1", "[::1]") or h.startswith("/") or h.startswith("@"):
        return True
    return re.fullmatch(r"127\.\d{1,3}\.\d{1,3}\.\d{1,3}", h) is not None


def split_hosts(text):
    return [h for h in text.split(",")] if text is not None else []


def url_hosts(url):
    """Hosts of a postgres:// URL, and whether it names a service."""
    rest = url.split("://", 1)[1]
    query = ""
    if "?" in rest:
        rest, query = rest.split("?", 1)
    authority = rest.split("/", 1)[0]
    if "@" in authority:
        authority = authority.rsplit("@", 1)[1]
    hosts = []
    for spec in authority.split(",") if authority else []:
        if spec.startswith("["):
            hosts.append(spec[1:spec.find("]")] if "]" in spec else spec[1:])
        else:
            hosts.append(unquote(spec.rsplit(":", 1)[0] if spec.count(":") == 1 else spec))
    params = {}
    for pair in query.split("&") if query else []:
        k, _, v = pair.partition("=")
        params[unquote(k)] = unquote(v)
    if "host" in params:
        hosts = split_hosts(params["host"])
    if "hostaddr" in params:
        hosts += split_hosts(params["hostaddr"])
    return hosts, "service" in params


def conninfo_hosts(text):
    params = {}
    for m in re.finditer(r"(\w+)\s*=\s*('(?:[^'\\]|\\.)*'|\S*)", text):
        v = m.group(2)
        if v.startswith("'"):
            v = re.sub(r"\\(.)", r"\1", v[1:-1])
        params[m.group(1)] = v
    hosts = split_hosts(params.get("host")) + split_hosts(params.get("hostaddr"))
    return hosts, "service" in params


PSQL_ARG_OPTS = set("cdfhLopPRTUvF")
PSQL_LONG_ARG = {"--command", "--dbname", "--file", "--host", "--log-file", "--output",
                 "--port", "--pset", "--record-separator", "--table-attr", "--username",
                 "--set", "--variable", "--field-separator"}


def psql_target(args, env, outer_env):
    """Returns ("local", None) | ("hosts", [names]) | ("unknown", reason) | ("none", None)."""
    hosts, conn = [], []
    positional = []
    i = 0
    try:
        while i < len(args):
            a = literal(args[i])
            if a in ("--help", "-?", "--version", "-V") or a.startswith("--help="):
                return "none", None
            if a == "--":
                positional += args[i + 1:]
                break
            if a.startswith("--"):
                name, eq, attached = a.partition("=")
                if name in PSQL_LONG_ARG:
                    if eq:
                        word = _after_prefix(args[i], name + "=")
                    else:
                        i += 1
                        word = args[i] if i < len(args) else [("lit", "")]
                    if name == "--host":
                        hosts += split_hosts(value(word, env))
                    elif name == "--dbname":
                        conn.append(value(word, env))
                i += 1
                continue
            if a.startswith("-") and len(a) > 1:
                j = 1
                while j < len(a):
                    o = a[j]
                    if o in PSQL_ARG_OPTS:
                        if j + 1 < len(a):
                            word = _after_prefix(args[i], a[:j + 1])
                        else:
                            i += 1
                            word = args[i] if i < len(args) else [("lit", "")]
                        if o == "h":
                            hosts += split_hosts(value(word, env))
                        elif o == "d":
                            conn.append(value(word, env))
                        break
                    j += 1
                i += 1
                continue
            positional.append(args[i])
            i += 1
        if positional:
            conn.append(value(positional[0], env))  # dbname; the second is the user
        for c in conn:
            low = c.lower()
            if low.startswith("postgres://") or low.startswith("postgresql://"):
                h, svc = url_hosts(c)
            elif "=" in c:
                h, svc = conninfo_hosts(c)
            else:
                continue
            if svc:
                return "unknown", "it names a service, whose host is in a service file"
            hosts += h
    except Unknown as e:
        return "unknown", str(e)
    if not hosts:
        for var in ("PGHOST", "PGHOSTADDR"):
            v = env.get(var, outer_env.get(var)) if var in env or var in outer_env else None
            if var in env and env[var] is None:
                return "unknown", f"${var} is set from something that can't be read"
            if v:
                hosts += split_hosts(v)
        svc = env.get("PGSERVICE", outer_env.get("PGSERVICE"))
        if not hosts and (svc or ("PGSERVICE" in env)):
            return "unknown", "$PGSERVICE names a service, whose host is in a service file"
    remote = [h for h in hosts if not is_local(h)]
    if remote:
        return "hosts", remote
    return "local", None


def _after_prefix(parts, prefix):
    """The word with its first `len(prefix)` literal characters removed."""
    first = parts[0]
    if first[0] == "lit" and first[1].startswith(prefix):
        rest = first[1][len(prefix):]
        return ([("lit", rest)] if rest else []) + parts[1:]
    return parts


# ---------------------------------------------------------------------------
# Commands


WRAPPERS_ARG = {  # wrapper -> its options that take a value
    "sudo": set("ugpCDhrt"), "nice": {"n"}, "timeout": {"s", "k"},
    "stdbuf": set("ioe"), "caffeinate": {"t", "w"},
}
SIMPLE_WRAPPERS = {"command", "exec", "nohup", "builtin", "noglob", "time"}
SHELLS = {"bash", "sh", "zsh", "dash", "ksh"}
SSH_ARG = set("bcDEeFIiJLlmOoPpQRSWw")


def base(word):
    return literal(word).rsplit("/", 1)[-1]


def analyse(src, env, outer_env, findings, where=None, depth=0):
    """Adds ("hosts"|"unknown", data, where) for each psql run in src."""
    if depth > 6:
        findings.append(("unknown", "it nests commands too deep to read", where))
        return
    tokens, subs = lex(src)
    for s in subs:
        analyse(s, dict(env), outer_env, findings, where, depth + 1)
    segment = []
    for kind, data in tokens + [("sep", "\n")]:
        if kind == "word":
            segment.append(data)
            continue
        if segment:
            run_segment(segment, env, outer_env, findings, where, depth)
        segment = []


def run_segment(words, env, outer_env, findings, where, depth):
    local_env = dict(env)
    i = 0
    # Leading assignments and keywords.
    prefix = {}
    while i < len(words):
        a = assigned(words[i], local_env)
        if a:
            prefix[a[0]] = a[1]
            local_env[a[0]] = a[1]
            i += 1
            continue
        if literal(words[i]) in KEYWORDS:
            i += 1
            continue
        break
    if i >= len(words):
        env.update(prefix)  # plain assignments stay for the rest of the command
        return
    while i < len(words):
        name = base(words[i])
        if name in ("export", "declare", "typeset", "local", "readonly"):
            for w in words[i + 1:]:
                a = assigned(w, local_env)
                if a:
                    env[a[0]] = a[1]
            return
        if name == "env":
            i += 1
            while i < len(words):
                w = literal(words[i])
                a = assigned(words[i], local_env)
                if a:
                    local_env[a[0]] = a[1]
                elif w in ("-u", "--unset", "-C", "--chdir", "-S"):
                    i += 1
                elif not w.startswith("-"):
                    break
                i += 1
            continue
        if name in SIMPLE_WRAPPERS:
            i += 1
            while i < len(words) and literal(words[i]).startswith("-"):
                i += 1
            continue
        if name in WRAPPERS_ARG:
            opts = WRAPPERS_ARG[name]
            i += 1
            while i < len(words) and literal(words[i]).startswith("-"):
                w = literal(words[i])
                if len(w) == 2 and w[1] in opts:
                    i += 1
                i += 1
            if name == "timeout" and i < len(words):
                i += 1  # the duration
            continue
        if name == "xargs":
            i += 1
            while i < len(words) and literal(words[i]).startswith("-"):
                w = literal(words[i])
                if len(w) == 2 and w[1] in "IiLlnPsEd":
                    i += 1
                i += 1
            continue
        break
    if i >= len(words):
        return
    cmd, args = words[i], words[i + 1:]
    name = base(cmd)
    if name == "psql":
        verdict, data = psql_target(args, local_env, outer_env)
        if verdict in ("hosts", "unknown"):
            findings.append((verdict, data, where))
        return
    if name in SHELLS or name == "eval":
        texts = []
        if name == "eval":
            texts = [" ".join(_text_or_raw(w, local_env) for w in args)]
        else:
            for k, w in enumerate(args):
                if literal(w).startswith("-") and "c" in literal(w)[1:] and k + 1 < len(args):
                    texts = [_text_or_raw(args[k + 1], local_env)]
                    break
        for t in texts:
            analyse(t, dict(local_env), outer_env, findings, where, depth + 1)
        return
    if name in ("docker", "podman", "kubectl", "docker-compose", "oc"):
        # psql run inside a container: its own environment; no host = the
        # container's own database. Only -e/--env values carry over.
        for k, w in enumerate(args):
            if base(w) == "psql":
                cenv = {}
                for j in range(k):
                    lw = literal(args[j])
                    if lw in ("-e", "--env") and j + 1 < k:
                        a = assigned(args[j + 1], local_env)
                        if a:
                            cenv[a[0]] = a[1]
                    elif lw.startswith("--env="):
                        a = assigned(_after_prefix(args[j], "--env="), local_env)
                        if a:
                            cenv[a[0]] = a[1]
                verdict, data = psql_target(args[k + 1:], cenv, {})
                if verdict in ("hosts", "unknown"):
                    findings.append((verdict, data, where))
                return
        return
    if name in ("ssh",):
        k = 0
        while k < len(args) and literal(args[k]).startswith("-"):
            w = literal(args[k])
            if len(w) == 2 and w[1] in SSH_ARG:
                k += 1
            k += 1
        if k < len(args):
            dest = literal(args[k]).rsplit("@", 1)[-1]
            rest = " ".join(_text_or_raw(w, local_env) for w in args[k + 1:])
            sub = []
            analyse(rest, {}, {}, sub, None, depth + 1)
            tokens, _ = lex(rest)
            runs_psql = sub or any(kind == "word" and base(d) == "psql" for kind, d in tokens)
            if runs_psql:
                findings.append(("hosts", [dest + " (over ssh)"], where))
        return


def _text_or_raw(word, env):
    try:
        return value(word, env)
    except Unknown:
        return literal(word)


# ---------------------------------------------------------------------------


def clean(host):
    h = re.sub(r"[\x00-\x1f\x7f]", "", host).strip()
    return h[:100] + ("…" if len(h) > 100 else "")


def decide(command, outer_env):
    findings = []
    analyse(command, {}, outer_env, findings)
    if not findings:
        return None
    hosts, unknown = [], []
    for verdict, data, _ in findings:
        if verdict == "hosts":
            for h in data:
                h = clean(h)
                if h not in hosts:
                    hosts.append(h)
        elif data not in unknown:
            unknown.append(data)
    parts = []
    if hosts:
        parts.append("psql would connect to " + ", ".join(hosts)
                     + ", which is not a local database.")
    if unknown:
        parts.append("psql's database host can't be told from the command ("
                     + "; ".join(unknown) + ").")
    return " ".join(parts)


ASK = " Allow it?"
DENY = (" Refused, because this app can't ask first. Don't run it another way:"
        " give the user the command, so they can run it themselves.")


def in_codex(data):
    return os.environ.get("KEEL_APP") == "codex" or (
        isinstance(data, dict) and isinstance(data.get("turn_id"), str))


def main():
    raw = sys.stdin.read()
    data = None
    try:
        data = json.loads(raw)
        command = (data.get("tool_input") or {}).get("command") or ""
        if not isinstance(command, str):
            return
        reason = decide(command, os.environ)
    except Exception:  # never let a bug wave a production psql through
        reason = "The psql guard could not read this command, so it can't tell which database psql would reach."
    if reason:
        codex = in_codex(data) or (data is None and '"turn_id"' in raw)
        json.dump({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny" if codex else "ask",
            "permissionDecisionReason": reason + (DENY if codex else ASK),
        }}, sys.stdout)


# ---------------------------------------------------------------------------
# Self-test: each case runs guard-psql.sh as the hook would.
# (command, expected: None = no output, "ask" = ask, extra env, words the
# reason must hold, words it must not hold)

SECRET = "s3cr3tpw"
CASES = [
    # local
    ("psql", None, {}, [], []),
    ("psql -d karmasuite -c 'select 1'", None, {}, [], []),
    ("psql -h localhost -U postgres karmasuite", None, {}, [], []),
    ("psql -h 127.0.0.1 -p 5433 db", None, {}, [], []),
    ("psql --host=::1 db", None, {}, [], []),
    ("psql -h /tmp db", None, {}, [], []),
    ("psql postgresql://postgres:" + SECRET + "@localhost:5432/karmasuite -c 'select 1'", None, {}, [], []),
    ("psql 'postgres://u@127.0.0.1/db?sslmode=disable'", None, {}, [], []),
    ("psql 'postgresql:///karmasuite?host=/var/run/postgresql'", None, {}, [], []),
    ("psql 'host=localhost dbname=x user=y password=" + SECRET + "'", None, {}, [], []),
    ("cd ~/karmasuite/karmasuite && psql -h localhost -c '\\dt'", None, {}, [], []),
    ("DB=postgres://u:" + SECRET + "@localhost/db; psql \"$DB\" -c 'select 1'", None, {}, [], []),
    ("export DATABASE_URL=postgresql://localhost/karmasuite && psql $DATABASE_URL", None, {}, [], []),
    ("PGPASSWORD=" + SECRET + " PGHOST=localhost psql -U postgres db", None, {}, [], []),
    ("/opt/homebrew/opt/libpq/bin/psql -h localhost db", None, {}, [], []),
    ("psql", None, {"PGHOST": "localhost"}, [], []),
    ("psql -h localhost db", None, {"PGHOST": "prod.example.com"}, [], []),
    ("psql --help", None, {"PGHOST": "prod.example.com"}, [], []),
    ("psql -h localhost -c 'select 1' 2>&1 | head -20", None, {}, [], []),
    # not running psql
    ("grep -rn psql scripts/", None, {}, [], []),
    ("which psql", None, {}, [], []),
    ("brew install libpq && echo 'psql -h prod.example.com is blocked'", None, {}, [], []),
    ("git commit -m \"guard psql -h prod.example.com calls\"", None, {}, [], []),
    ("git commit -m \"$(cat <<'EOF'\nks: psql guard\n\npsql -h prod.example.com now asks.\nEOF\n)\"", None, {}, [], []),
    ("docker exec -it pg psql -U postgres -c 'select 1'", None, {}, [], []),
    ("docker compose exec db psql -U postgres", None, {"PGHOST": "prod.example.com"}, [], []),
    ("ls psql_dump; cat notes.psql", None, {}, [], []),
    ("echo psql # psql -h prod.example.com", None, {}, [], []),
    # another host
    ("psql -h prod.example.com -U admin db", "ask", {}, ["prod.example.com"], ["admin"]),
    ("psql -hprod.example.com db", "ask", {}, ["prod.example.com"], []),
    ("psql --host prod.example.com", "ask", {}, ["prod.example.com"], []),
    ("psql 'postgresql://neondb_owner:" + SECRET + "@ep-cool-1.us-east-2.aws.neon.tech/neondb?sslmode=require' -c 'select 1'",
     "ask", {}, ["ep-cool-1.us-east-2.aws.neon.tech"], [SECRET, "neondb_owner", "neondb?"]),
    ("psql \"host=db.internal port=5432 user=me password=" + SECRET + "\"", "ask", {}, ["db.internal"], [SECRET, "user=me"]),
    ("psql -d 'postgres://u:" + SECRET + "@10.0.0.5/x'", "ask", {}, ["10.0.0.5"], [SECRET]),
    ("cd /tmp; psql -h prod.example.com", "ask", {}, ["prod.example.com"], []),
    ("DB=postgres://u:" + SECRET + "@prod.example.com/db; psql \"$DB\"", "ask", {}, ["prod.example.com"], [SECRET]),
    ("PGPASSWORD=" + SECRET + " psql -h prod.example.com -U me db", "ask", {}, ["prod.example.com"], [SECRET]),
    ("PGHOST=prod.example.com psql db", "ask", {}, ["prod.example.com"], []),
    ("export PGHOST=prod.example.com; psql db", "ask", {}, ["prod.example.com"], []),
    ("psql db", "ask", {"PGHOST": "prod.example.com"}, ["prod.example.com"], []),
    ("/opt/homebrew/opt/libpq/bin/psql -h prod.example.com", "ask", {}, ["prod.example.com"], []),
    ("echo start && psql -h localhost -c 1 && psql -h prod.example.com -c 1", "ask", {}, ["prod.example.com"], []),
    ("psql -h localhost,prod.example.com db", "ask", {}, ["prod.example.com"], []),
    ("env PGHOST=prod.example.com psql", "ask", {}, ["prod.example.com"], []),
    ("sudo -u postgres psql -h prod.example.com", "ask", {}, ["prod.example.com"], []),
    ("bash -c 'psql -h prod.example.com -c 1'", "ask", {}, ["prod.example.com"], []),
    ("echo $(psql -h prod.example.com -tAc 'select 1')", "ask", {}, ["prod.example.com"], []),
    ("docker exec pg psql -h prod.example.com -U me", "ask", {}, ["prod.example.com"], []),
    ("ssh bastion 'psql -c 1'", "ask", {}, ["bastion"], []),
    ("psql -h prod.example.com <<'SQL'\nselect 1;\nSQL", "ask", {}, ["prod.example.com"], []),
    # can't tell
    ("psql \"$DATABASE_URL\" -c 'select 1'", "ask", {}, ["$DATABASE_URL is not set"], []),
    ("psql -h $DBHOST db", "ask", {}, ["$DBHOST"], []),
    ("psql \"$(cat .db-url)\"", "ask", {}, ["command substitution"], []),
    ("psql 'service=prod'", "ask", {}, ["service"], []),
    ("psql", "ask", {"PGSERVICE": "prod"}, ["service"], []),
    ("source .env && psql \"$DATABASE_URL\"", "ask", {}, ["$DATABASE_URL"], []),
]


def self_test():
    import subprocess
    here = os.path.dirname(os.path.abspath(__file__))
    hook = os.path.join(here, "guard-psql.sh")
    base_env = {k: v for k, v in os.environ.items()
                if not k.startswith("PG") and k != "DATABASE_URL"}
    failed = 0
    runs = [(c, want, extra, must, must_not, False) for c, want, extra, must, must_not in CASES]
    # The same cases as Codex sends them: every "ask" becomes "deny".
    runs += [(c, "deny" if want == "ask" else want, extra, must, must_not, True)
             for c, want, extra, must, must_not in CASES]
    for command, want, extra, must, must_not, codex in runs:
        env = dict(base_env, **extra)
        env.pop("KEEL_APP", None)
        call = {"hook_event_name": "PreToolUse", "tool_name": "Bash",
                "tool_input": {"command": command, "description": "x"}}
        if codex:
            call.update(turn_id="t-1", model="m", permission_mode="bypassPermissions")
        payload = json.dumps(call)
        p = subprocess.run([hook], input=payload, capture_output=True, text=True, env=env)
        out = p.stdout.strip()
        got, reason = None, ""
        if out:
            o = json.loads(out)["hookSpecificOutput"]
            got, reason = o["permissionDecision"], o["permissionDecisionReason"]
        problems = []
        if p.returncode != 0:
            problems.append(f"exit {p.returncode}: {p.stderr.strip()}")
        if got != want:
            problems.append(f"got {got!r}, want {want!r} ({reason})")
        problems += [f"reason lacks {w!r}: {reason}" for w in must if w not in reason]
        problems += [f"reason leaks {w!r}: {reason}" for w in must_not + [SECRET] if w in reason]
        if problems:
            failed += 1
            print("FAIL", "(codex)" if codex else "(claude)", repr(command), *problems, sep="\n  ")
    # Speed: a command without psql must leave at once (no python started).
    import time
    payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "ls -la"}})
    t = time.time()
    for _ in range(20):
        subprocess.run([hook], input=payload, capture_output=True, text=True, env=base_env)
    ms = (time.time() - t) / 20 * 1000
    print(f"{len(runs) - failed}/{len(runs)} cases pass (Claude Code and Codex); no-psql call {ms:.0f} ms")
    return 1 if failed else 0


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        sys.exit(self_test())
    main()
