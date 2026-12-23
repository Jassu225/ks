# ks-neon

KarmaSuite's Neon database, in Claude Code and in Codex:

- the two Neon connections, `neon` (can write) and `neon-ro` (read-only on Neon's side), from `.mcp.json`;
- the Neon guard (`scripts/protect-neon-branch.sh`): keeps every connection that can write off production;
- the Neon rules (`rules/neon.md`), added to every session by its SessionStart hook.

They are a plugin of their own, apart from `ks-karmasuite`, because Codex asks the user to approve a plugin's
hooks again after ANY change to the plugin. Kept small, this plugin changes rarely, and a release of
KarmaSuite's skills or rules asks for nothing.

## How it is used

It is on KarmaSuite's shared plugin list (`keel project plugins add ks-neon@karmasuite`), which `keel setup
sync` applies on each Mac. Keel (2.45.0 or later, `keel-plugin.json` `requires`) installs it in Codex too,
switched on in KarmaSuite's worktrees only.

- **Claude Code:** sign in to both connections once per Mac (`/mcp`, below).
- **Codex:** approve its hooks in `/hooks` once per Mac, and again after every release of this plugin. Keel
  starts no Codex session while they aren't approved: an unapproved hook is skipped without a word, and its
  call goes through.

## In Codex

`.codex-plugin/plugin.json` names the hooks and the servers; there must be no `plugin.json` at the plugin's
root (Codex would let it win, and load no servers). Measured with Codex 0.179.0:

- Tool names have no plugin in them: `mcp__neon__…`, `mcp__neon_ro__…`. The guard tells the apps apart by the
  hook's input (Codex sends a `turn_id`). When a server of the person's own Codex config has the same name,
  Codex adds `_<12 hex>` to both, and the guard then counts neither as read-only.
- The guard carries `"onFailure": "block"`: when it crashes, times out or prints unreadable JSON, the call is
  refused (Claude Code reads the same field since v2.1.295). It prints only JSON, or nothing: plain text would
  be taken as "allow" in Codex. Any other `onFailure` value would make Codex drop the whole hooks
  file without a word; `tests/run.sh` checks for it.
- A hook can refuse, not ask. The guard only refuses, so it is the same in both apps.

## Tests

`tests/run.sh`: the manifests (versions equal in both and in the marketplace, no root `plugin.json`), the hooks
file (`onFailure` only `block`), and the Neon guard as both
apps name its tools, with broken copies of the plugin.

## Neon: two connections and the guard

**The connections.** Switching the plugin on brings both (`.mcp.json`); nothing
is added by hand.

| Connection | Tools are named (Claude Code; Codex) | Production branch | Other branches |
|---|---|---|---|
| `neon` (can write) | `mcp__plugin_ks-neon_neon__…`; `mcp__neon__…` | refused by the guard, reads too | allowed |
| `neon-ro` (`?readonly=true`) | `mcp__plugin_ks-neon_neon-ro__…`; `mcp__neon_ro__…` | allowed; Neon keeps it read-only (one known exception below) | allowed, the same way |

- **Sign in once per connection:** `/mcp`, pick `plugin:ks-neon:neon`,
  then `plugin:ks-neon:neon-ro`. Claude Code keeps a sign-in per address,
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
every MCP server with "neon" in its name. What it protects is data, in `neon.json`. It denies a call when:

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
4. **`neon.json` cannot be read** (not valid JSON, or not an object; while it
   is missing, a `profile.json` beside it is read for its `neon`): every Neon call is refused and the file is named, so a
   bad edit does not switch the guard off silently.

Every rule applies wherever the plugin is switched on, in any folder, to every
Neon connection: the connections come with the plugin, and the whole guard
comes with them. So where the plugin is on in another project, a Neon
connection added by hand there also has to name its branch.

**Allowed on purpose: a new branch made from production** (`create_branch`).
It copies production into a new branch and does not change production. Both
forms pass: with no parent named (Neon then takes the default branch), and
with production named as `parent_id`. That second form is the one exception to
rule 1, written as data: `copy_from` in `neon.json` names the tool and the
argument in which a protected branch may stand. Production's id anywhere else
in that call is still refused. The new branch holds a full copy of
production's data, which `neon` can then read and change.

**The read-only connection may name any branch.** Neon keeps it read-only
(with the one known exception under "What 'read-only' does not stop"), so the
guard does not keep it from any branch; only the connections that can write
are kept off production. Comparing a dev branch with production
(`compare_database_schema`) therefore goes through `neon-ro`: on `neon` the
call names production and is refused.

**Production's ids** (`neon.json`, given by the owner on 2026-11-29): the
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

