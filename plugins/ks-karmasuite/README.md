# ks-karmasuite

KarmaSuite's **project profile** for the `keel` workflow: everything that is
KarmaSuite's own, kept out of the generic plugin.

**Switch it on in KarmaSuite only.** Nothing in this plugin checks which
project it is in: its hooks run the same wherever it is switched on. Keeping it to KarmaSuite is done
by where it is switched on, not by a test inside it.

| Part | What it holds |
|---|---|
| `profile.json` | What the `keel` plugin reads: the project it is for (its remote), its worktree folder, copies and setup, its rules files, its sources (Linear, Slack, Grain, Vercel, Loom), its knowledge base, its review loop (`review.loop`: `greploop`) and what its master session alone gets: the plugins it loads (`master.plugins`: `ks-master`) and its rules (`master.rules`: `rules/master.md`). |
| `rules/karmasuite.md` | KarmaSuite's rules: coding conventions, Linear and Slack use, where the Slack templates are. Named in `profile.json` (`rules`), so the `keel` plugin adds them to a session's context in the KarmaSuite checkout and its worktrees |
| `rules/master.md` | Rules for KarmaSuite's keel master session only (`karmasuite-master`): PR review requests and `/ks-master:pr-review`. Named in `profile.json` (`master.rules`), so keel appends it to the master's system prompt at its start or restart (it survives compaction); no other session reads it |
| `.mcp.json` | `atlassian`, Atlassian's MCP server, for Loom videos (see "Loom") |
| `.codex-plugin/plugin.json` | The plugin's Codex form: skills, `.mcp.json` and the hooks (see "In Codex") |
| `hooks/hooks.json`, `scripts/guard-psql.sh`, `scripts/guard-psql.py` | The psql guard: before a Bash call that runs `psql`, asks the user first when it connects to a host that is not local (localhost, 127.x, ::1, a socket, or no host); also asks when the host can't be told from the command (a variable not set in it, a command substitution, a service file). The question names the host only, never the connection string. Local psql runs unasked. In Codex, where a hook can't ask, it refuses instead and the agent gives the user the command to run. Its hook entry carries `"onFailure": "block"`: when it crashes or times out, the call is refused. In Codex it runs from the person's `~/.codex/hooks.json` (see "In Codex"). A script (tsx, npx) can still reach a database without psql. `scripts/guard-psql.sh --self-test` runs its cases, as both apps send them |
| `stash/` | Stashed, not loaded (Claude Code reads only `commands/`, `skills/` and `bin/` at the plugin's root): the deploy command (`stash/commands/deploy.md`, `/ks-karmasuite:deploy`: list the commits in `main` not yet in `live`, post them, pull `main` into `live` and push), its scripts, `bin/` wrappers and evals. Move them back to bring it back |
| `slack-templates/` | The PR review request and the release announcement, with KarmaSuite's channels: plain files the rules point at |
| `scripts/quality-*.sh`, `scripts/typecheck.sh` | Format (Prettier), lint (ESLint) and type-check the changed TypeScript files, on request only (`bin/quality-*.sh`); no hook runs them |
| `keel-plugin.json` jobs, `scripts/memory-*.sh`, `scripts/docs-pull.sh` | Run by keel-board's daemon on each Mac. `memory-push` and `memory-pull` sync the shared Claude memory clone. `docs-pull` keeps the knowledge base clone (`knowledge.path`, `~/git/ks-docs`) current: at the daemon's start, every 30 minutes and on wake, `git pull --ff-only origin main`, only when the clone is on `main` with no tracked file changed (untracked files are left alone). It skips with a summary otherwise, when this Mac has no clone or when no `knowledge.path` is set, fails on a diverged clone or no network, and never commits, pushes, stashes or resets. `tests/docs-pull.sh` runs its cases |
| `scripts/strip-tracked-claude.sh` | Removes the repository's tracked `.claude` files before and after a worktree is made |
| `bin/ks-codex-hooks`, `scripts/codex-hooks.py`, `scripts/codex-launcher.sh`, `scripts/codex-hook.sh` | The psql guard in Codex, from the person's own hooks file, approved once per Mac; see "In Codex" |
| `bin/ks-update`, `scripts/ks-update.sh` | Brings ks-karmasuite up to date in the checkout and in every worktree; you run it (see "Updating") |
| `bin/ks-loom-upload`, `bin/ks-loom-title` | Loom uploads: the signed S3 PUT and the video's title from its PR; see "Loom" |
| `skills/` | `add-page-ai-chat`, `create-report-agent` |

## How it is used

- **The profile** is read by the `keel` plugin's scripts, for a project on this
  Mac's list (`keel project add`) whose remote it names. That needs no install:
  `keel` finds this folder beside itself, or in any known marketplace's copy of
  its repo (this one's: karmasuite).
- **Everything else** (the psql guard, the skills) is this
  plugin's own and is loaded by Claude, so the plugin must be switched on in
  the KarmaSuite checkout. It is on KarmaSuite's shared plugin list
  (`keel project plugins list`), which `keel setup sync` applies on each Mac.
  When it is not switched on, a session in KarmaSuite says so in its first
  lines and `keel doctor` warns (`profile:plugin`): until then the
  psql guard is not running.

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

- No hook runs them, in either app (the Stop and SubagentStop hooks were taken out on 2026-12-23, at the user's word). `quality-format.sh` fixes what Prettier can, then checks; `quality-lint.sh` does the same with ESLint; `quality-typecheck.sh` type-checks. All three are on PATH in a session, for when a check is asked for; a failed check exits 2.
- All three look only at the changed `.ts`/`.tsx` files (staged, unstaged, untracked, and everything on the branch against `main`), in the repository the session is in.

**`.quality-ignore`** — optional file in the target repo root that excludes paths from that set. One pattern per line, matched as a fixed substring against the repo-relative path; `#` comments and blank lines ignored:

```
# broken on main since KAR-9999, tracked separately
apps/www/src/legacy/report-builder.tsx
```

Use it only for files that are *already* failing on the main branch — otherwise a one-line comment edit pulls them into the changed set and fails the hook for whoever touched them. It suppresses real errors rather than fixing them, so keep the list short and justify every entry.

## Neon

The Neon connections, their guard and their rules are the `ks-neon` plugin's (`plugins/ks-neon`), on
KarmaSuite's plugin list beside this one. See its README.

## In Codex

`.codex-plugin/plugin.json` (no `plugin.json` at the root) gives Codex the skills and the Atlassian connection,
but **no hooks** (`"hooks": {}`): Codex would ask to approve a plugin's own hooks again after every release, a
skill line or the version alone included, and skip them without a word until then. The psql guard runs in Codex
from the person's own `~/.codex/hooks.json` instead, approved once per Mac:

1. **`! ks-codex-hooks install`** (it writes `~/.codex` and `~/.local/bin`, which the agents' sandbox blocks):
   copies the launcher to `~/.local/bin/ks-codex-hook` and appends one PreToolUse entry (`Bash`, timeout 10,
   `"onFailure": "block"`) at the end of `~/.codex/hooks.json`, with a backup. Nothing else in the file is
   changed or moved: Codex ties an entry's approval to its place, so one put before Keel's would take Keel's
   approval away.
2. **Approve it once in Codex's `/hooks`.** Nothing writes the approval for you.
3. **`ks-codex-hooks check`** says whether the launcher is current and the entry is there, approved and on
   (it asks `codex app-server`). An unapproved or changed entry is skipped silently, even with `block`, so
   **Keel starts no KarmaSuite Codex session** while it is missing, not approved or switched off: the entry is
   declared in `keel-plugin.json` (`userHooks`, keel 2.61.0 or newer, hence `requires`).

- **The launcher** (`scripts/codex-launcher.sh`) fires in every Codex session and folder. Where ks-karmasuite isn't
  switched on it leaves at once: on means the nearest `.codex/config.toml` naming `plugins."ks-karmasuite@karmasuite"`
  (else the person's own) has it enabled, looked up from the tool call's folder (its `workdir`) and from the
  session's, either one counting; a file it can't read counts as on. A `cd` into KarmaSuite from a session
  elsewhere isn't seen. Where it is on, it runs `scripts/codex-hook.sh` from `keel root ks-karmasuite`,
  found at each run, and refuses the call when that folder can't be found.
- **Fails closed:** a crash, a timeout, or a deleted launcher refuses the call (measured with Codex 0.179.0). A
  deleted launcher refuses every Codex shell call, in every folder, until `ks-codex-hooks install` runs again.
- **The trade-off:** after the one approval, a release's changed guard code runs without Codex asking again.
- **Changing the entry's text** (command, matcher, timeout, onFailure) makes every Mac approve it again: `remove`,
  then `install`. `ks-codex-hooks remove` takes it out; entries after it move up and need approving again.
- The psql guard refuses instead of asking (a Codex hook can't ask), and the agent gives the user the command.

`tests/run.sh` checks the manifests, runs the psql guard's cases, `tests/codex-hooks.sh` (the launcher and the
installer, no Codex) and `tests/docs-pull.sh`.

See Keel's `plugins/keel/scripts/README.md` (https://github.com/Jassu225/keel), "Profiles", for every field of
`profile.json` and how to write one for another project.
