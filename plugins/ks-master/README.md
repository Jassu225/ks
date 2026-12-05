# ks-master

KarmaSuite's own skills for its keel master session, `karmasuite-master`.
Nothing in it is meant for any other session.

**How it loads.** ks-karmasuite's `profile.json` names it for the master:

```json
"master": { "plugins": ["ks-master"] }
```

keel's master launcher (`claude-keel-master`) reads that field and loads each
plugin it lists for the master's session only (`--plugin-dir`, from this
marketplace's copy of the repo, switched on for that session). Keel holds no
KarmaSuite name: it only knows that a profile may list extra master plugins.

**Never install it** (`claude plugin install ks-master@karmasuite`), and keep it
out of the ks-suite bundle: an installed copy, even switched off, stops the
launcher's copy loading. `"defaultEnabled": false` keeps it off anywhere it is
loaded without the launcher switching it on. Its skill also checks that it runs
in `karmasuite-master` before doing anything.

## Skills

| Skill | What it does |
|---|---|
| `/ks-master:pr-review <Slack link>` | From a review request in the PR review channel: 👀 on the message, a cloud Claude Code session that runs `/code-review high` on the PR, comments its P0 and P-critical findings and approves it, the master watching the PR with `gh` until the approval lands, then ✅ on the message and the 👀 removed |

Running the skill is the user's request for those reactions (and removing the
👀) on that one message, which the master's rules otherwise forbid.

The cloud session is started with `claude --cloud` in a new window of the
master's tmux session, since `--cloud` needs an interactive terminal. The
master doesn't wait for a message from it (a cloud session can message back
only while Remote Control is connected there): it watches the PR's reviews
instead, every 2 minutes for up to an hour.
