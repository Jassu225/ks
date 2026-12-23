# ks-karmasuite

KarmaSuite's **project profile** for the `keel` workflow: everything that is
KarmaSuite's own, kept out of the generic plugin.

**Switch it on in KarmaSuite only.** Nothing in this plugin checks which
project it is in: its hooks, its Neon connections and their
guard run the same wherever it is switched on. Keeping it to KarmaSuite is done
by where it is switched on, not by a test inside it.

| Part | What it holds |
|---|---|
| `profile.json` | What the `keel` plugin reads: the project it is for (its remote), its worktree folder, copies and setup, its rules files, its sources (Linear, Slack, Grain, Vercel, Loom), its knowledge base, its review loop (`review.loop`: `greploop`) and what its master session alone gets: the plugins it loads (`master.plugins`: `ks-master`) and its rules (`master.rules`: `rules/master.md`). Also the Neon guard's data (`neon`) |
| `rules/karmasuite.md` | KarmaSuite's rules: coding conventions, Linear and Slack use, where the Slack templates are. Named in `profile.json` (`rules`), so the `keel` plugin adds them to a session's context in the KarmaSuite checkout and its worktrees |
| `rules/master.md` | Rules for KarmaSuite's keel master session only (`karmasuite-master`): PR review requests and `/ks-master:pr-review`. Named in `profile.json` (`master.rules`), so keel appends it to the master's system prompt at its start or restart (it survives compaction); no other session reads it |
| `rules/neon.md`, `scripts/session-rules.sh` | Which Neon connection to use, and how. The plugin's own SessionStart hook adds it to every session the plugin is switched on in, with the connections and the guard it describes |
| `.mcp.json` | The two Neon connections: `neon` (can write) and `neon-ro` (`?readonly=true`: Neon removes every write tool and runs SQL read-only); and `atlassian`, Atlassian's MCP server, for Loom videos (see "Loom") |
| `hooks/hooks.json`, `scripts/protect-neon-branch.sh` | The Neon guard: before a Neon MCP tool call, denies one that touches the protected (production) branch, unless it comes through the plugin's read-only connection; see "Neon: two connections and the guard" |
| `hooks/hooks.json`, `scripts/guard-psql.sh`, `scripts/guard-psql.py` | The psql guard: before a Bash call that runs `psql`, asks the user first when it connects to a host that is not local (localhost, 127.x, ::1, a socket, or no host); also asks when the host can't be told from the command (a variable not set in it, a command substitution, a service file). The question names the host only, never the connection string. Local psql runs unasked. Covers Claude Code's Bash tool only, and a script (tsx, npx) can still reach a database without psql. `scripts/guard-psql.sh --self-test` runs its cases |
| `stash/` | Stashed, not loaded (Claude Code reads only `commands/`, `skills/` and `bin/` at the plugin's root): the deploy command (`stash/commands/deploy.md`, `/ks-karmasuite:deploy`: list the commits in `main` not yet in `live`, post them, pull `main` into `live` and push), its scripts, `bin/` wrappers and evals. Move them back to bring it back |
| `slack-templates/` | The PR review request and the release announcement, with KarmaSuite's channels: plain files the rules point at |
| `hooks/hooks.json`, `scripts/quality-*.sh`, `scripts/typecheck.sh` | Format (Prettier) and lint (ESLint) the changed TypeScript files at the end of every turn; `quality-typecheck.sh` type-checks them on request |
| `scripts/strip-tracked-claude.sh` | Removes the repository's tracked `.claude` files before and after a worktree is made |
| `bin/ks-update`, `scripts/ks-update.sh` | Brings ks-karmasuite up to date in the checkout and in every worktree; you run it (see "Updating") |
| `bin/ks-loom-upload`, `bin/ks-loom-title` | Loom uploads: the signed S3 PUT and the video's title from its PR; see "Loom" |
| `skills/` | `add-page-ai-chat`, `create-report-agent` |

## How it is used

- **The profile** is read by the `keel` plugin's scripts, for a project on this
  Mac's list (`keel project add`) whose remote it names. That needs no install:
  `keel` finds this folder beside itself, or in any known marketplace's copy of
  its repo (this one's: karmasuite).
- **Everything else** (format and lint, the Neon guard, the
  skills) is this
  plugin's own and is loaded by Claude, so the plugin must be switched on in
  the KarmaSuite checkout. It is on KarmaSuite's shared plugin list
  (`keel project plugins list`), which `keel setup sync` applies on each Mac.
  When it is not switched on, a session in KarmaSuite says so in its first
  lines and `keel doctor` warns (`profile:plugin`): until then neither the
  Neon guard nor the format and lint hooks are running.

## Updating

Run **`! ks-update`** in a KarmaSuite session (or `ks-update` in a terminal), in
the checkout or any of its worktrees, then `/reload-plugins` (or restart) in
each open session. `--check` only reports.

`claude plugin update` alone isn't enough. Claude Code writes a worktree's own
local install record (`~/.claude/plugins/installed_plugins.json`) once, at the
first session there, at that day's version, and nothing moves it afterwards:
`claude plugin update --scope local` in a worktree updates the checkout's
record, `claude plugin uninstall` there acts on the checkout's settings, and
auto-update skips these records. So a worktree keeps loading an old copy.
`ks-update`:

1. in the checkout, refreshes the `karmasuite` marketplace and runs `claude
   plugin update ks-karmasuite@karmasuite --scope local`;
2. backs up `installed_plugins.json` (`.bak-ks-update-<time>` beside it);
3. sets every worktree record of the plugin level with the checkout's
   (version, install folder, commit, `auto` on), skipping worktrees whose
   folder is gone;
4. prints what changed: plugin, folder, from → to.

It writes `~/.claude/plugins`, which the agents' sandbox blocks, so you run it,
not an agent. Keel's own plugins get the same from `keel update`.
`--self-test` checks it against a throwaway checkout, worktree and records.

## Code review: Greptile

Greptile reviews every KarmaSuite PR (its GitHub app is installed on
`karmasuite/karmasuite`). `profile.json` names its review loop,
`"review": { "loop": "greploop", "rerequest": "@greptileai" }`. The `keel`
plugin runs the loop on a PR it opens in auto-mode, before the plan's tests.
Greptile reviews a PR by itself only when it opens, so after each push to an
open PR made outside the loop, sessions post the `rerequest` text as a PR
comment to get the new commits reviewed.

`greploop` is Greptile's own skill (`greptileai/skills`, MIT), not part of this
plugin. It uses only `git` and `gh` and needs no API key: it comments
`@greptile review`, waits up to ten minutes for Greptile's check, fixes and
resolves the comments, pushes, and repeats until 5/5 with none open, or for 5
rounds at most.

**Install it once per Mac, globally:**

```sh
npx skills add greptileai/skills -g
```

Global, because auto-mode works in ticket worktrees: a project install puts the
skill in the checkout's untracked `.claude/skills`, which a worktree does not
get. `npx skills update` brings Greptile's updates. `gh` must be signed in
(`gh auth login`).

## Loom

Bug reports and walkthroughs often come as Loom videos, and test videos are
shared there. `.mcp.json` brings Atlassian's MCP server (`atlassian`,
`https://mcp.atlassian.com/v2/mcp`), which carries Loom's tools. `profile.json`
names Loom as a source for context and updates, and the rules (`rules/karmasuite.md`)
point agents here: **this section is the procedure agents follow** whenever
they read, upload or rename a Loom.

- **Read:** a video's transcript, metadata and action items by its share URL
  (`getLoomObjectsContent`), and a temporary MP4 download
  (`getLoomVideoDownloadUrl`).
- **Upload and rename:** a local video, such as keel-browser test-video's
  `review.mp4`, and its title and description (`updateLoomObjectMetadata`).
  Visibility stays owner or workspace, never public. An upload is four steps:
  1. `createLoomObjectUpload` (content type `video/mp4`, the file's size in
     bytes) returns an S3 PUT URL and temporary STS credentials.
  2. The agent writes that result to `upload.json` in the ticket's
     gitignored workflow folder (Write tool) and runs `ks-loom-upload <video>
     --upload-json <that file>` (`scripts/loom-upload.py`, on PATH) as its own
     one-line Bash command, with no heredoc and no `cd` before it: a
     multi-line command can stop an auto-mode run on a permission prompt.
     Never sign or send the PUT any other way. The helper deletes the file as soon
     as it has read it, signs the PUT with SigV4 and uploads the video through
     the sandbox's proxy (no sandbox exclusion needed), then prints the
     `completionPayload`. `curl --aws-sigv4` can't do this: the object key
     holds a timestamp with `:`, which S3 signs as `%3A` and curl signs raw
     (403 SignatureDoesNotMatch).
  3. `publishLoomObject` with the payload's `keyPath` and `fileName` returns
     the share URL.
  4. `updateLoomObjectMetadata` sets the title `ks-loom-title [<PR>]`
     (`scripts/loom-title.py`) prints: `<ticket ID> - <PR title without its
     conventional-commit prefix>`, first word capitalised
     (`fix(expense-actuals): (KAR-13587) render ENA rows…` →
     `KAR-13587 - Render ENA rows…`). The PR's title, not Linear's: a ticket
     can have several PRs, each with its own video.

  Loom drops MP4 chapter markers, so wherever a Loom link is posted, the
  test-video chapters go beside it as start times. `--self-test` on either
  helper checks it (the signer against AWS's published SigV4 examples).
- **Only when asked:** sharing with people, comments, and changes to videos the
  agent didn't upload.

- **Sign in once:** `/mcp`, pick `plugin:ks-karmasuite:atlassian`, sign in
  with your Atlassian account, choose the site linked to KarmaSuite's Loom
  workspace and approve Loom's read and write permissions. A Loom workspace not linked to an
  Atlassian Cloud site doesn't show up there.
- It sees only the videos your Loom account can see.
- The same server also carries Atlassian's other tools (Jira, Confluence);
  KarmaSuite's tickets stay in Linear.

## Format, lint and type check

- `quality-format.sh` and `quality-lint.sh` are this plugin's Stop and SubagentStop hooks. Each fixes what it can, then checks; a failed check exits 2, so Claude goes back and fixes it.
- `quality-typecheck.sh` is not a hook (too heavy for every turn): it is on PATH in a session, and agents run it once per phase.
- All three look only at the changed `.ts`/`.tsx` files (staged, unstaged, untracked, and everything on the branch against `main`), in the repository the session is in.

**`.quality-ignore`** — optional file in the target repo root that excludes paths from that set. One pattern per line, matched as a fixed substring against the repo-relative path; `#` comments and blank lines ignored:

```
# broken on main since KAR-9999, tracked separately
apps/www/src/legacy/report-builder.tsx
```

Use it only for files that are *already* failing on the main branch — otherwise a one-line comment edit pulls them into the changed set and fails the hook for whoever touched them. It suppresses real errors rather than fixing them, so keep the list short and justify every entry.

## Neon: two connections and the guard

**The connections.** Switching the plugin on brings both (`.mcp.json`); nothing
is added by hand.

| Connection | Tools are named | Production branch | Other branches |
|---|---|---|---|
| `neon` (can write) | `mcp__plugin_ks-karmasuite_neon__…` | refused by the guard, reads too | allowed |
| `neon-ro` (`?readonly=true`) | `mcp__plugin_ks-karmasuite_neon-ro__…` | allowed; Neon keeps it read-only (one known exception below) | allowed, the same way |

- **Sign in once per connection:** `/mcp`, pick `plugin:ks-karmasuite:neon`,
  then `plugin:ks-karmasuite:neon-ro`. Claude Code keeps a sign-in per address,
  and the two addresses differ.
- **Prove the read-only one, once, after signing in:** through `neon-ro`, on
  the production branch, `SHOW transaction_read_only` must answer `on`. The
  guard reads the connection's address; that Neon honours it is Neon's part
  (with OAuth the mode is fixed at sign-in).
- **Remove a Neon connection added by hand** (`claude mcp remove neon`,
  `claude mcp remove neon-ro`, in the checkout it was added in). Claude Code
  treats a plugin's connection with the same address as a hand-added one as a
  duplicate and keeps the hand-added one, under its old tool names. The guard
  counts every connection that is not the plugin's own as one that can write,
  so production stays refused there, reads included.
- **Permission rules name tools:** rules written for `mcp__neon__…` do not
  match the plugin's tool names and have to be written again for them.

**The guard** (`scripts/protect-neon-branch.sh`, a PreToolUse hook) runs for
every MCP server with "neon" in its name. What it protects is data under `neon`
in `profile.json`. It denies a call when:

1. **It touches production on a connection that can write.** An id of
   `protected_branches` or `protected_computes` stands anywhere in the
   arguments (under any name, in a list, inside `call_api`'s path), and the
   connection is not the plugin's read-only one. Read-only means: the tool is
   this plugin's, and that server's address in this plugin's `.mcp.json` is
   `https://mcp.neon.tech/…` with `readonly=true` exactly once. Not its name,
   and not a settings file.
2. **It changes the production project as a whole.** One of `project_tools`
   that names a project of `protected_projects`; or one of `api_tools`
   (`call_api`) with a method other than GET or HEAD whose path is that project
   and does not go on to one of its branches or computes, or has a `..` step.
3. **It names no branch.** One of `require_branch` without its branch argument:
   Neon then picks the branch itself (the default branch; for a snapshot, its
   source branch), and that may be production. Likewise one of `project_tools`
   without `project_id`.
4. **`profile.json` cannot be read** (missing, not valid JSON, or a `neon` that
   is not an object): every Neon call is refused and the file is named, so a
   bad edit does not switch the guard off silently.

Every rule applies wherever the plugin is switched on, in any folder, to every
Neon connection: the connections come with the plugin, and the whole guard
comes with them. So where the plugin is on in another project, a Neon
connection added by hand there also has to name its branch.

**Allowed on purpose: a new branch made from production** (`create_branch`).
It copies production into a new branch and does not change production. Both
forms pass: with no parent named (Neon then takes the default branch), and
with production named as `parent_id`. That second form is the one exception to
rule 1, written as data: `copy_from` in `profile.json` names the tool and the
argument in which a protected branch may stand. Production's id anywhere else
in that call is still refused. The new branch holds a full copy of
production's data, which `neon` can then read and change.

**The read-only connection may name any branch.** Neon keeps it read-only
(with the one known exception under "What 'read-only' does not stop"), so the
guard does not keep it from any branch; only the connections that can write
are kept off production. Comparing a dev branch with production
(`compare_database_schema`) therefore goes through `neon-ro`: on `neon` the
call names production and is refused.

**Production's ids** (`profile.json`, given by the owner on 2026-11-29): the
branch `br-round-breeze-217777`, its compute `ep-young-night-859618`, the
project `shiny-king-488253`. A compute added to production later (a read
replica, say) has its own `ep-…` id and must be added to
`protected_computes`: until then it can be restarted or deleted by that id
without the guard seeing it.

**What "read-only" does not stop** (tried on a dev branch through `neon-ro`,
2026-11-29, Postgres 15):

- Neon's read-only mode is a READ ONLY transaction around each statement. The
  role it logs in as is the database owner, and the compute is the normal
  read-write one. Nothing in the database itself refuses a write.
- Changing or deleting existing rows is refused (INSERT, UPDATE, DELETE, MERGE,
  a writing CTE, `SELECT … FOR UPDATE`, `nextval`), also under
  `EXPLAIN ANALYZE`.
- **New objects can be created:** `EXPLAIN ANALYZE CREATE TABLE … AS SELECT …`
  and `EXPLAIN ANALYZE CREATE MATERIALIZED VIEW … AS …` succeed and leave a
  permanent table or view, which the read-only connection cannot drop again.
  That can copy rows into a new table and use disk.
- `ANALYZE <table>` runs: it rewrites planner statistics, not rows.
- Not tried: several statements in one call (`COMMIT; …`,
  `SET TRANSACTION READ WRITE; …`), `COPY`, functions with side effects.

The guard does not read SQL, so it stops none of these. What would is a
read-only database role on that connection: then the database refuses, not the
transaction.

**Limits.** It guards against accidents, not against someone hiding an id.

- A Neon server whose name has no "neon" in it is not guarded.
- `call_api` can send any request to Neon's API: only requests that name
  something protected are stopped.
- An id written with percent-escapes is not recognised.
- A compute id inside a pooled host name (`ep-…-pooler.…`) is not recognised:
  `-` counts as part of an id. No Neon tool takes a host name or a connection
  string as an argument today.

See Keel's `plugins/keel/scripts/README.md` (https://github.com/Jassu225/keel), "Profiles", for every field of
`profile.json` and how to write one for another project.
