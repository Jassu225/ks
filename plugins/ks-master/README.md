# ks-master

KarmaSuite's own skills for its keel master session, `karmasuite-master`.
Nothing in it is meant for any other session.

**How it loads.** ks-karmasuite's `profile.json` names it for the master:

```json
"master": { "plugins": ["ks-master"] }
```

keel's master launcher (`keel master start`) reads that field and loads each
plugin it lists for the master's session only (`--plugin-dir`, from this
marketplace's copy of the repo, switched on for that session). Keel holds no
KarmaSuite name: it only knows that a profile may list extra master plugins.

**Never install it** (`claude plugin install ks-master@karmasuite`), and keep it
off KarmaSuite's plugin list: an installed copy, even switched off, stops the
launcher's copy loading. `"defaultEnabled": false` keeps it off anywhere it is
loaded without the launcher switching it on. Its skill also checks that it runs
in `karmasuite-master` before doing anything.

## Skills

| Skill | What it does |
|---|---|
| `ks-master:pr-review <Slack link>` | From a review request in the PR review channel: 👀 on the message, a cloud review of the PR that comments its P0 and P-critical findings and approves it, the master watching the PR with `gh` until the approval lands, then ✅ on the message and the 👀 removed. In Claude Code the review is a cloud Claude Code session running `/code-review high`; in Codex it is a Codex cloud session with the same task, never a Claude Code session (not tried yet: whether it can comment and approve depends on the ChatGPT workspace's Codex cloud and its GitHub access). Not an `@codex review` comment: OpenAI documents no approval for it |

Running the skill is the user's request for those reactions (and removing the
👀) on that one message, which the master's rules otherwise forbid.

The cloud session is started with `keel session start --cloud` (keel 2.38.0 or
newer; for Codex, keel 2.50.0 or newer, with `--app codex`), which prints its
link (Codex: its id) and opens no window. The
master doesn't wait for a message from it (a cloud session can message back
only while Remote Control is connected there): it watches the PR's reviews
instead, every 2 minutes for up to an hour.

## In Codex

A Codex master gets these skills from Keel, not from a Codex install: at the master's start Keel's hook lists
each skill of the profile's `master.plugins` (name, description, `SKILL.md` path) in the session's context, and
says that `$ARGUMENTS` is what the user wrote after the name. Only skills reach it that way, no hooks and no
connections. `.codex-plugin/plugin.json` is there because every plugin in this repository has a Codex form
(`tests/plugins.sh`); a master plugin's is not used. `KEEL_MASTER_NAME` is set in both apps' masters.
