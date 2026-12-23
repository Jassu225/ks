# KarmaSuite master rules

For KarmaSuite's keel master session (`karmasuite-master`) only. keel adds this
file to the master's system prompt (`master.rules` in `profile.json`); no other
session reads it.

## PR review requests

- The team asks for pull request reviews in Slack, in the PR review channel
  (`C051A3TSM5K`).
- When the user hands you a review request there (its Slack link) to review,
  use the skill `ks-master:pr-review` with that link (the `ks-master` plugin,
  loaded for this session only). Don't review the PR in this session yourself:
  the skill has a cloud review do it (in Claude Code a cloud Claude Code
  session; in Codex Codex's own cloud review, never a Claude Code session).
- Running that skill is the user's request for the reactions on that one
  message: 👀 while the review runs, then ✅ in its place once the PR is
  approved (the 👀 removed). It allows no other Slack reaction, reply or
  message.
- The review always approves the PR, and comments its P0 and P-critical
  findings on it. Don't hold back or undo an approval because of findings.
- Each review runs in its own cloud session, so
  several can run at once. One that never approved keeps its 👀; tell the user
  and leave it.
