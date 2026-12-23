---
name: pr-review
description: Review a KarmaSuite pull request from its Slack review request. Given the Slack link to a review request in the PR review channel, marks it 👀, has a cloud review run on the PR (in Claude Code a cloud Claude Code session with /code-review at high effort; in Codex Codex's own cloud review, asked for with an @codex review comment), comment its P0 and P-critical findings and approve the PR, then swaps the Slack message's 👀 for ✅. Use when the user hands the master a PR review request link to review.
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
   this master runs in Codex, nothing means Claude Code. In Codex, step 3 is
   "3 (Codex)" and step 4 is "4 (Codex)", below; never start a Claude Code
   cloud session from Codex.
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

## 3. Start the cloud review (Claude Code)

Keel starts it without a window and prints its link.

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

5. It takes up to 90 seconds and prints the cloud session's `claude.ai/code`
   link: tell the user that link. If it fails, tell the user what it printed,
   leave 👀 in place, and stop.

## 3 (Codex). Ask Codex's cloud for the review

Codex reviews a PR in its cloud when a PR comment asks it to (`@codex review`;
OpenAI's docs: https://developers.openai.com/codex/integrations/github). Whether
it can approve is up to the Codex cloud setup of the user's account: there is
no fallback here, and this session never approves the PR itself.

1. Note the time: `date -u +%Y-%m-%dT%H:%M:%SZ` (the start, for step 4).
2. Comment on the PR, as one shell call, the body in single quotes (so it must
   hold no `'`):

   ```
   gh pr comment <number> --repo karmasuite/karmasuite --body '<body>'
   ```

   The body, word for word:

   > @codex review
   >
   > Comment every P0 and P1 finding as an inline review comment on the line it
   > is about: what is wrong and the fix, in a few sentences each. Then approve
   > this pull request, with a short review body listing those findings (or
   > "No P0 or P1 findings."). Change no code: no commits, no pushes.

3. Tell the user the comment's link (`gh pr comment` prints it). If it fails,
   tell the user what it printed, leave 👀 in place, and stop.

## 4 (Codex). Wait for Codex's review

As in step 4 below, every 2 minutes for up to 60 minutes, one bare `gh` call
per shell call: `gh pr view <number> --repo karmasuite/karmasuite --json reviews,state`.
Done when `reviews` has a review submitted after the start time by an author
whose login contains `codex` (any case). If it is `APPROVED`, go on to step 5.
If it is not (Codex reviewed but didn't approve), tell the user, with the
review's state, leave 👀 in place, and stop without ✅. Merged, closed, or 60
minutes without a review: the same.

## 4. Wait for the approval (Claude Code)

A cloud session may not be able to message the master, so the master watches
the PR instead. Who approves: `gh api user --jq .login` (its own shell call),
the account the cloud session acts as.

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
   approval, and the cloud session's link (in Codex: the `@codex review`
   comment's link).
