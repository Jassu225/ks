---
name: pr-review
description: Review a KarmaSuite pull request from its Slack review request. Given the Slack link to a review request in the PR review channel, marks it 👀, has a cloud review run on the PR (a cloud session of the app the master runs in: Claude Code's with /code-review at high effort, or Codex's), comment its P0 and P-critical findings and approve the PR, then swaps the Slack message's 👀 for ✅. Use when the user hands the master a PR review request link to review.
argument-hint: <Slack link to the review request>
---

# PR review from a Slack review request

Input: the Slack link the user gave (in Claude Code, `$ARGUMENTS`), a link to a PR review request, such as
`https://karmasuite.slack.com/archives/C051A3TSM5K/p1796295212744549`.

**Running this skill is the user's request for the Slack reactions on that one
message:** 👀 (`eyes`) while the review runs, replaced by ✅ (`white_check_mark`)
when it is done (the 👀 is removed then). It allows nothing else in Slack: no
replies, no other messages.

## 1. Check where it runs, and read the request

1. Run `echo "$KEEL_MASTER_NAME"` as its own shell call. Unless it prints
   `karmasuite-master`, stop: this skill runs only in the KarmaSuite master.
   Then `echo "${CODEX_THREAD_ID:+codex}"` (its own shell call): `codex` means
   this master runs in Codex, nothing means Claude Code. Steps 3 and 4 say what
   differs in Codex; never start a Claude Code cloud session from Codex.
2. From the link, take the channel (the `archives/<channel>` part) and the
   message `ts`: the `p` number with a dot before its last six digits
   (`p1796295212744549` → `1796295212.744549`). The channel must be
   `C051A3TSM5K`, the PR review channel; for any other, stop and say so.
3. Read the message: `slack message thread C051A3TSM5K <ts>`. Find the PR it
   asks to review: a `github.com/karmasuite/karmasuite/pull/<number>` link.
   None, or more than one, and the user didn't say which: ask the user.
4. `gh pr view <number> --repo karmasuite/karmasuite --json number,title,headRefName,state,url`
   (its own shell call). Stop if the PR is not open. Take the ticket ID (`KAR-…`)
   from the title or branch, if there is one.

## 2. Mark the request seen

`slack reaction add C051A3TSM5K <ts> eyes`. An `already_reacted` answer is
fine.

## 3. Start the cloud review

Keel starts it, in the cloud of the app this master runs in, without a window.

1. Note the time: `date -u +%Y-%m-%dT%H:%M:%SZ` (the start, for step 4).
2. Session name: `<ticket> PR <number> review` (no ticket: `PR <number> review`).
3. The checkout: `git rev-parse --show-toplevel` in the master's folder.
4. Start it, as one shell call with nothing before or after it, the task in
   single quotes (so it must hold no `'`):

   ```
   keel session start --cloud '<task>' --name "<session name>" --dir <checkout>
   ```

   The task, word for word except the placeholders:

   > Review pull request #<number> in karmasuite/karmasuite (<PR URL>).
   > 1. Check out its branch (`<headRefName>`) and run `/code-review high` on it.
   > 2. Comment every P0 and P-critical finding on the PR as an inline review
   >    comment on the line it is about: what is wrong and the fix, in a few
   >    sentences each.
   > 3. Approve the PR, with a short review body listing the findings you
   >    commented (or "No P0 or P-critical findings.").
   > 4. Change no code: no commits, no pushes. Do not merge.
   > 5. When done, reply with the PR link, the number of findings you
   >    commented and the state of the approval.

   **In Codex**, the same command and task with three changes: add
   `--app codex`, leave out `--name`, and write the task's first point as

   > 1. Check out its branch (`<headRefName>`) and review every change the pull
   >    request makes against its base branch: read the code around each change,
   >    and check each finding in the code before you report it. P-critical
   >    means P1 here.

5. It takes up to two minutes and prints the cloud session's `claude.ai/code`
   link (in Codex: its id and the command that opens it): tell the user that.
   If it fails, tell the user what it printed, leave 👀 in place, and stop.

## 4. Wait for the approval

A cloud session may not be able to message the master, so the master watches
the PR instead. Who approves: `gh api user --jq .login` (its own shell call),
the account the cloud session acts as; in Codex, also an account whose login
contains `codex` (any case). This session never approves the PR itself.

Every 2 minutes, for up to 60 minutes: one bare `gh` call per shell call (in a
shell loop, after `cd …&&` or in a pipe, `gh` runs sandboxed and fails), with
a `sleep 120` run in the background between them:

`gh pr view <number> --repo karmasuite/karmasuite --json reviews,state`

Done when `reviews` has an `APPROVED` review by that login submitted after
the start time. If the PR is merged or closed meanwhile, or 60 minutes pass
without the approval: tell the user (with the cloud session's link), leave
👀 in place, and stop without ✅.

## 5. Mark it done

1. `slack reaction add C051A3TSM5K <ts> white_check_mark`, then
   `slack reaction remove C051A3TSM5K <ts> eyes` (a `no_reaction` answer is
   fine).
2. Tell the user, in one short message: the PR, how many P0 and P-critical
   findings were commented (count the approver's review comments since the
   start: `gh api repos/karmasuite/karmasuite/pulls/<number>/comments`), the
   approval, and the cloud session's link (in Codex: the command that opens it).
