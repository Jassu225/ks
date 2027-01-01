# KarmaSuite's plugin in Claude Code and in Codex

Handed over by the Keel session on 2026-12-23. This document is the KS repository's from now on: Keel's
own comparison (`docs/claude-code-vs-codex.md` in the Keel repository) no longer lists KarmaSuite's parts.
As of ks-karmasuite 0.12.1 (not committed yet), ks-master 0.1.4, keel 2.44.2, Claude Code 2.1.357, Codex
0.179.0. Read from the code; what was measured says so.

Marks: **Same**; **Partly** (works, something missing); **Missing** (not there in Codex); **Wrong** (there,
but says something untrue in Codex).

## 1. Where it stands

`ks-karmasuite` is made for Claude Code: Codex never loads it today. What works in Codex works because Keel
reads that part itself (the profile, the rules it names, worktree setup, daemon jobs). Until the guards run
there, keep KarmaSuite's database tickets in Claude Code. The plan (section 3) is for Codex to install the
plugin whole.

### The plugin's own parts

| Part | Claude Code | Codex today | Status |
|---|---|---|---|
| Project rules (`karmasuite.md`), source rules (Linear, Slack, Grain, Vercel, Loom) | Yes | Yes, added by Keel | Same, but see "Wrong" below |
| Neon rules (`rules/neon.md`) | The plugin's SessionStart hook | Not added | Missing |
| Neon guard on production (`protect-neon-branch.sh`) | Refuses | Doesn't run | Missing |
| Guard on `psql` to a host that isn't local (`guard-psql.sh`) | Asks first (not tried yet in bypass mode) | Doesn't run | Missing |
| Neon connections `neon`, `neon-ro` | Yes | Not there | Missing |
| Atlassian connection (Looms are read and uploaded through it) | Yes | Not there, so the Loom rules can't be followed | Missing |
| Skills `add-page-ai-chat`, `create-report-agent` | Yes | Not loaded | Missing |
| Commands `quality-typecheck.sh`, `ks-loom-upload`, `ks-loom-title` | On PATH | Not on PATH | Missing |
| Format and lint after each turn and each subagent | Stop and SubagentStop hooks | No hook; Keel's Codex page tells the agent to run the project's checks before each commit | Partly |
| Master's PR review (`ks-master:pr-review`) | Starts a Claude Code cloud session | Skill loads, and would start a Claude Code cloud session | Wrong |
| `ks-master` as a plugin | Whole | Skills only, no hooks (it has none) | Same in effect |
| Worktree setup, Slack templates, `greploop` | Yes | Yes (`greploop` is installed for both apps on Mac A) | Same |
| Memory sync between Macs (jobs `memory-push`, `memory-pull`) | Yes | The jobs run, but carry Claude Code's memory, which Codex doesn't read | Missing (Keel's backlog, section 5) |

### Texts that are wrong in Codex

| Text | Problem |
|---|---|
| `rules/karmasuite.md`, "Do not run ESLint or Prettier manually — hooks handle …" | No hook does it there. Keel's `rules/codex.md` says to run format, lint and type checks before each commit, so the agent gets both |
| `skills/add-page-ai-chat/SKILL.md`, "Hooks handle prettier/eslint/tsc on Stop" | The same (and `tsc` isn't a hook in Claude Code either) |
| `rules/neon.md` | Tool names in Claude Code's form (`mcp__plugin_ks-karmasuite_neon__…`); Codex's differ (section 3) |
| `skills/add-page-ai-chat/SKILL.md`, "use AskUserQuestion" | Claude Code's tool. Say what to do, not which tool |

### Around the plugin (Mac A; the other Mac not checked)

| Part | Claude Code | Codex |
|---|---|---|
| Vercel connection (the Vercel rule says to use it) | Added by hand in the checkout | None |
| Serena, Notion connections | Added by hand in the checkout | None. Keel's research skills work without Serena |
| `test-writer` agent (the repository's `CLAUDE.md`: always use it for tests) | `.claude/agents/test-writer.md` in the karmasuite repository | Codex reads no agent files |

`psql`, `docker` and `npx` are allowed by the user's own `~/.codex/rules/default.rules` on Mac A: outside the
sandbox and without a question. Left so on purpose (2026-12-23), since tickets use `psql` on local databases and
a question would stop an auto-mode run. `gcloud` and `vercel` ask first in both apps since keel 2.41.0.

## 2. What the user decided (2026-12-23)

They said "let's go with your recommendation" to the points marked (rec.), and the rest in their own words.

1. **PR review from a master in Codex starts Codex's own cloud review,** never a Claude Code cloud session.
2. **`psql` to a host that isn't local, in Codex:** refuse, and have the agent give the user the command to
   run. A Codex hook can refuse but not ask. Local stays free. (rec.)
3. **Format and lint in Codex:** open again. It was "before each commit, by a rule, not after each turn" (rec.),
   because Keel's hook has 15 s in Codex and these get 60 s each. Since the plugin now brings its own hooks
   (section 3), that limit is gone: they could run after each turn in Codex too, as in Claude Code. The user's to
   decide again.
4. **Vercel connection:** not in ks-karmasuite (changed 2026-12-31): a Keel plugin of its own, in Keel's
   backlog. Serena later.
5. **Atlassian connection:** comes along, since Looms need it. (rec.)
6. **Memory sync:** stays in this plugin for now. Later Keel does it natively, then it is removed here.
7. **Codex installs ks-karmasuite whole** (decided in the Keel session, later the same day): the plugin brings its
   own hooks and its own connections in Codex. Keel neither runs the plugin's hooks nor writes its connections.

## 3. Proposal: who does what

Measured with Codex 0.179.0 on 2026-12-23, by this session and Keel's (fake model, local dummy servers, a
throwaway `CODEX_HOME`; no Neon, no sign-in). Scripts kept in this session's scratchpad (`codex-plugin-measure/`).

**Keel's side** (for any project's own plugin; nothing of KarmaSuite in it). Built as keel 2.45.0 (tested with
the real Codex and a stand-in plugin; not pushed yet). Guide: Keel's `docs/keel-plugins.md`, "In Codex too".

- Installs the plugin in Codex, switches it on in the project's worktrees only, and keeps it up to date. A plugin
  has a Codex form when it has `.codex-plugin/plugin.json`; its version must equal `.claude-plugin/plugin.json`'s,
  or Keel sees Codex as behind for ever.
- Won't start a Codex session while the plugin's hooks aren't approved, aren't named in its manifest, or were
  dropped by Codex; and won't bring a new release of a plugin with hooks into Codex while a Codex session using it
  is open.
- Puts the plugin's `bin/` on PATH at the start of a Codex session (Codex doesn't: measured, "not found").

**What Codex does with a plugin (measured):**

- **Manifest:** `.codex-plugin/plugin.json` and NO `plugin.json` at the root. With
  `{"name","version","description","hooks":"./hooks/hooks.json","mcpServers":"./.mcp.json","skills":"./skills/"}`
  skills, hooks and the http servers of `.mcp.json` all load. A root `plugin.json` never brings a server, in any
  form tried, and wins over `.codex-plugin/plugin.json` when both are there. Codex reads
  `.claude-plugin/marketplace.json`, so no second marketplace file.
- **Tool names:** no plugin prefix: `mcp__neon__…`, `mcp__neon_ro__…` (every `-` becomes `_`), and `Bash` for the
  shell. A server of the person's own with the same name can clash (then Codex adds `_<12 hex>` to both).
- **Hook environment:** `CLAUDE_PLUGIN_ROOT`, `CLAUDE_PLUGIN_DATA`, `PLUGIN_ROOT`, `PLUGIN_DATA` are set, and
  `${CLAUDE_PLUGIN_ROOT}` in a hook's command is expanded. No `CODEX_*` variable. The folder is the session's.
  The plugin is copied to `$CODEX_HOME/plugins/cache/<marketplace>/<plugin>/<version>/`.
- **Telling the apps apart:** the hook input has `turn_id` (not on SessionStart), `model`, `permission_mode`.
- **SessionStart:** `additionalContext` reaches the model (as a developer message), on `startup` and `resume`.
- **PreToolUse deny:** refuses MCP and shell calls; exit 2 with stderr does too. The model gets "Tool call
  blocked by PreToolUse hook: <reason>". Exit 0 with `{}` or with nothing lets the call through.
- **Failures:** exit 1, a timeout, or broken JSON starting with `{` let the call through, unless the hook entry
  has `"onFailure": "block"` (values `continue`, `block`; on the command hook object). Then they refuse.
  Plain text that isn't JSON is taken as "Completed" and the call goes through, even with `block`. An unknown
  `onFailure` value makes Codex drop the whole hooks file without a word.
- **Approval:** an unapproved hook is skipped without a word, and the call goes through. Approval is
  `[hooks.state."<key>"]` with `trusted_hash` and `trusted_content_hash` (the two halves of `hooks/list`'s
  `currentHash`). ANY change to the plugin (a skill's line, the version alone) makes it "modified": the hook then
  fails ("plugin contents changed; hook approval required"), which lets the call through, or refuses it with
  `onFailure: block`. So every release needs a new `/hooks` approval on each Mac with Codex.
- **The person's own `~/.codex/hooks.json`** (measured 2027-01-01, Codex 0.179.0): an entry there is approved
  by its own text (command, matcher, timeout, onFailure; reformatting or an unknown key doesn't matter) and its
  place, key `<file>:<event>:<group>:<handler>`, with one `trusted_hash`. Changing, deleting or recreating the
  script the command runs keeps the approval. An entry put BEFORE another takes that one's key, and both stop
  running; appending keeps every other approval. Unapproved or changed: skipped silently, even with `block`.
  `"onFailure": "block"` works there: exit 1, a timeout, broken JSON, or a missing command (127) refuse the call.
  Matchers `Bash`, `*` or none match the shell tool (tool_name `Bash`; `exec_command` and `shell` don't). The
  hook runs under zsh (non-login, `.zshenv` only) with Codex's environment and `cwd` in its input.
  `codex app-server` (`initialize`, then `hooks/list` with `{"cwds":[…]}`) lists each hook's `trustStatus` and
  `enabled` in about 25 ms. A plugin's `"hooks": {}` loads none of its hooks, even with `hooks/hooks.json`
  there; the key left out loads `hooks/hooks.json`.
- **Update during a session:** Codex deletes the old version's folder; the open session keeps the old guard's
  path. With `onFailure: block` every matched call is refused until the session restarts; without it, unguarded.
- **Stop:** `{"decision":"block","reason":…}` continues the turn with the reason. `SubagentStop` exists as an event.

**Built (2026-12-23, not committed).** Every plugin here has a Codex form (`.codex-plugin/plugin.json`, no root
`plugin.json`); `tests/plugins.sh` checks all of them.

- **ks-neon 0.1.0** (new): both Neon connections, the Neon guard (Codex tool names, `"onFailure": "block"`), the
  Neon rules through its SessionStart hook. Its hooks are named in its Codex manifest. `tests/run.sh`: 33
  checks. Run in the real Codex (fake model, local stand-in servers): hooks load and approve, production through
  `neon` and `neon_ro` (stand-in, not Neon's read-only address) refused, a dev branch passes, the rules reach
  the model.
- **ks-karmasuite 0.13.0**: ALL its Neon parts moved to ks-neon (connections, guard, rules, `neon.json`, the
  profile's `neon`). Codex form: skills, the Atlassian connection and the hooks, so everything that runs in Claude
  Code runs in Codex (the user's decision): the psql guard (refusing in Codex, `"onFailure": "block"`). The
  format and lint hooks were taken out of both apps (the user, 2026-12-23); format, lint and type check are
  on-request scripts on PATH. Cost: a `/hooks` approval after every ks-karmasuite release, on each Mac
  with Codex. Texts true in both apps: keel skills named as skills, no AskUserQuestion or
  `dangerouslyDisableSandbox`; both skills open with "Steps at a glance" inside the first 8,000 bytes, and say
  to read the whole file when cut. `tests/run.sh`: 11 checks plus the psql guard's 112 cases.
- **ks-master 0.2.0**: Codex form (skills, no hooks). `pr-review` tells the apps apart (`CODEX_THREAD_ID`); in
  Codex it starts a Codex cloud session with the same task (section 4). Not tried yet.

**Release:** one push. A Mac then has no Neon connection and no Neon guard until the user adds `ks-neon` to
KarmaSuite's plugin list (`keel project plugins add ks-neon@karmasuite`): the connections leave with the
guard, so nothing is unguarded. A Neon connection added by hand would be, in that window. In Claude Code the
tools get new names (`mcp__plugin_ks-neon_neon__…`): sign in again (`/mcp`), and permission rules naming the
old tools stop matching. Before release: a refused production call in a real Codex session against Neon.

**This repository's side (the plan it was built from):**

| Part | What to do |
|---|---|
| Codex manifest | `.codex-plugin/plugin.json` as above, version equal to `.claude-plugin/plugin.json` and the marketplace entry; a test that they match |
| Connections | `neon`, `neon-ro` (ks-neon) and Atlassian (ks-karmasuite) come from `.mcp.json` in both apps |
| Both guards | `"onFailure": "block"` on their hook entries (Claude Code documents the same field since v2.1.295: a failed start, an exit other than 0 or 2, a timeout or unreadable output refuses). Print only JSON; when something inside goes wrong, exit non-zero, never print plain text. A test that `onFailure` holds only `block` |
| Telling the apps apart | `turn_id` in the input means Codex (SessionStart: the plugin root under `/plugins/cache/`). `CLAUDE_PLUGIN_ROOT` is set in both, and scripts still fall back to their own folder |
| Neon guard | Codex's names: `mcp__neon__…` writes, `mcp__neon_ro__…` reads only, and that only while `neon-ro`'s address in `.mcp.json` has `readonly=true`. Anything else with Neon in it is treated as one that can write. Server names could be made more distinctive to avoid a clash, but that changes Claude Code's names too: the user's to decide |
| `psql` guard | In Codex, answer `deny` with the reason and "give the user the command to run" instead of `ask`. Also when `python3` is missing |
| Format and lint hooks | Per section 2, point 3: in Codex either leave at once, or block the turn (`{"decision":"block","reason":…}`) |
| Neon rules | The SessionStart hook as today; it reaches the model in Codex too |
| Rules and skills | One text that is true in both apps: Neon by connection name and both tool-name forms; format and lint per app; no Claude-only tool names. Codex puts only the first 8,000 bytes of a named skill in the context, and both skills are longer (18,064 and 12,173 bytes): the essentials first |
| Vercel | Not here: a Keel plugin of its own (Keel's backlog, 2026-12-31) |
| PR review | Section 4 |
| `test-writer` | In the karmasuite repository, not here: a skill both apps can use, with the agent file pointing to it. `CLAUDE.md` there names the agent |

**Order**

Guard and connections arrive together, in one version: Keel can't hold a server back. keel 2.45.0 is released
first; ours puts `"requires": { "keel": ">=2.45.0" }` in `keel-plugin.json`, so it waits on a Mac with an older
Keel. Once a release has `.codex-plugin/plugin.json`, every Mac with Codex installs it by itself, and Codex
sessions in KarmaSuite don't start until the user has approved its hooks once in `/hooks`.

1. Build everything above, `neon` included, but don't release the Codex form yet.
2. In a real Codex session, see the Neon guard refuse production and the `psql` guard refuse a remote host.
3. Only then release the version that brings both.

**Why the guard must be seen working first:** a hook that isn't approved is skipped without a word, so `neon`
could write to production. `onFailure: block` covers a guard that crashes, times out or was changed; Keel's check
covers one that was never approved. `neon-ro` is kept read-only by Neon itself, with the one exception
`rules/neon.md` names (`EXPLAIN ANALYZE` of a statement that creates something).

## 4. PR review from a master in Codex

- **Decided:** a master in Codex starts a Codex cloud session, never a Claude Code one. `ks-master:pr-review`
  (ks-master 0.3.0) runs `keel session start --cloud --app codex` (keel 2.50.0 or newer) with the same task as in
  Claude Code (check out the branch, review every change against its base, comment P0 and P1 findings inline,
  approve, change no code). Not an `@codex review` comment: OpenAI documents no approval for it.
- The master watches the PR for an approval by its own `gh` login or by a login containing `codex`. It never
  approves the PR itself. Whether the Codex cloud session can comment and approve depends on the ChatGPT
  workspace's Codex cloud and its GitHub access. Not tried yet.

## 5. Not here

- **Memory:** in Keel's backlog ("Shared memory as a part of Keel, for every project and both apps"): Keel syncs
  it natively and Codex uses the same notes; then the two jobs go from this plugin.
- **Phone, the project pane, Keel's own rules and hooks:** Keel's comparison.

## 6. Backlog

- **Codex asks to approve a plugin's hooks again after every release** (2026-12-23). Built for ks-karmasuite
  (2027-01-01, the user's choice): its Codex manifest gives no hooks (`"hooks": {}`); `ks-codex-hooks install`
  (run by the person once per Mac) copies a launcher to `~/.local/bin/ks-codex-hook` and appends one entry to
  `~/.codex/hooks.json`, approved once in `/hooks`; the launcher leaves at once where the plugin is off and runs
  the guard from `keel root ks-karmasuite` where it is on. `ks-codex-hooks check` asks `codex app-server`
  whether the entry is there, approved and on. Trade-off: a release's changed guard code runs without Codex
  asking again. ks-neon keeps its own hooks (released rarely; Keel's check covers them, and a Neon install
  without this set-up never runs unguarded). Keel 2.61.0 starts no KarmaSuite Codex session while the entry
  is missing, not approved or switched off: `keel-plugin.json` declares it (`userHooks`) and requires keel
  2.61.0. Run end to end in the real Codex (fake model): a remote `psql` refused with the entry approved, also
  with the tool call's `workdir` in another folder; a missing launcher refuses every shell call.

- **Memory sync for Codex** (2026-12-23). ks-karmasuite's jobs `memory-push` and `memory-pull` sync Claude
  Code's memory folder between the Macs; Codex doesn't read it, so a Codex session neither sees nor adds to
  what the team's sessions learned. To find out: where Codex keeps its memories (its program has settings
  named `generate_memories`, `use_memories`, `memories`: not measured), whether Codex can be pointed at the same
  notes, and whether the jobs should sync Codex's folder too. Keel's backlog has the native version ("Shared
  memory as a part of Keel, for every project and both apps"); when Keel does it, the two jobs leave this
  plugin.

- **ks-karmasuite's `bin/` commands stay old after `/reload-plugins`** (2026-12-31, from the Keel session).
  Claude Code appends each plugin's `bin/` to PATH and leaves the old version's folder in front after an update,
  so the six commands (`quality-*.sh`, `ks-update`, `ks-loom-upload`, `ks-loom-title`) run the old scripts until
  the session restarts. Fixed in ks-karmasuite 0.13.1: each wrapper runs the script from
  `keel root ks-karmasuite`, falling back to its own copy (tried from the checkout, a worktree, and without
  keel on PATH; a Codex worktree not yet). Try each from the checkout, a Claude Code worktree and
  a Codex worktree (in Codex `keel root` answers Claude Code's install, which may be newer than a held Codex
  copy), and `ks-update` on its own. Codex itself is not affected: Keel sets PATH once at launch.

## 7. Open questions

1. Who approves the PR after a Codex cloud review (section 4)? Decided: the Codex cloud session, as the
   Claude Code one does; whether it can is the workspace's setup. Never this session. Not tried yet.
2. Is Codex cloud, with Code review, set up for the karmasuite repository?
3. Format and lint: decided no hooks in either app; on request only (`quality-*.sh` on PATH).
4. Anything more from Keel than section 3 lists? No; keel 2.45.0 is pushed.
5. Guards in a plugin of their own? Decided: yes, `ks-neon`, for the Neon guard and connections.
6. Distinctive Neon server names (to avoid a clash in Codex), at the cost of new tool names in Claude Code?
7. ks-karmasuite's hooks in Codex? Decided: yes, everything that runs in Claude Code runs in Codex. Since
   2027-01-01 from the person's `~/.codex/hooks.json`, approved once per Mac, not after every release.
8. `scripts/suggest-code-simplifier.sh`: removed. Its hook was taken out on 2026-04-01 (c10dafe); the script
   was left behind and ran in neither app.
