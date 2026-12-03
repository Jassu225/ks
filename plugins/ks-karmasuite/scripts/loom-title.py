#!/usr/bin/env python3
"""Print the title a PR's Loom video gets (ks-karmasuite).

Format: `<ticket ID> - <PR title without its conventional-commit prefix>`,
first word capitalised; with no ticket, the stripped title alone. The PR's
title, not Linear's: one ticket can have several PRs, each with its own video.

  fix(expense-actuals): (KAR-13587) render ENA rows at their final height on load
  -> KAR-13587 - Render ENA rows at their final height on load

The ticket is the first ID (`ABC-123`) in the PR title, else in its branch.

Usage:
  ks-loom-title [<PR number or URL>]         reads the PR with `gh pr view`
                                             (no argument: the current branch's PR)
  ks-loom-title --title "<PR title>" [--branch <branch>]
  ks-loom-title --self-test
"""

import json
import re
import subprocess
import sys

TICKET = re.compile(r"\b([A-Z][A-Z0-9]+-\d+)\b")
PREFIX = re.compile(r"^\s*[A-Za-z]+(\([^)]*\))?!?:\s*")


def loom_title(pr_title, branch=""):
    rest = PREFIX.sub("", pr_title, count=1)
    m = TICKET.search(rest) or TICKET.search(branch.upper())
    ticket = m.group(1) if m else None
    # Drop the ticket wherever the title names it: "(KAR-1)", "[KAR-1]", "KAR-1:".
    rest = re.sub(r"[(\[]\s*" + TICKET.pattern + r"\s*[)\]]\s*:?", " ", rest)
    rest = re.sub(TICKET.pattern + r"\s*:?", " ", rest)
    rest = " ".join(rest.split()).strip(" -:")
    rest = rest[:1].upper() + rest[1:]
    if not rest:
        raise SystemExit(f"ks-loom-title: nothing left of the PR title {pr_title!r}")
    return f"{ticket} - {rest}" if ticket else rest


def from_gh(pr):
    cmd = ["gh", "pr", "view", *([pr] if pr else []), "--json", "title,headRefName"]
    try:
        out = subprocess.run(cmd, check=True, capture_output=True, text=True).stdout
    except FileNotFoundError:
        raise SystemExit("ks-loom-title: gh is not installed")
    except subprocess.CalledProcessError as e:
        raise SystemExit(f"ks-loom-title: gh pr view failed: {e.stderr.strip()}")
    data = json.loads(out)
    return loom_title(data["title"], data.get("headRefName", ""))


def self_test():
    cases = [
        ("fix(expense-actuals): (KAR-13587) render ENA rows at their final height on load", "",
         "KAR-13587 - Render ENA rows at their final height on load"),
        ("feat: KAR-12 add budget export", "", "KAR-12 - Add budget export"),
        ("refactor(prisma)!: alphabetize Organization attributes", "kar-77-alphabetize",
         "KAR-77 - Alphabetize Organization attributes"),
        ("Fix the totals row", "", "Fix the totals row"),
        ("chore(deps): [KAR-5] bump next", "", "KAR-5 - Bump next"),
    ]
    for title, branch, want in cases:
        got = loom_title(title, branch)
        assert got == want, (title, got, want)
    print("ks-loom-title self-test: ok")


def main(argv):
    args = argv[1:]
    if args == ["--self-test"]:
        return self_test()
    if args[:1] == ["--title"] and len(args) in (2, 4):
        branch = args[3] if len(args) == 4 and args[2] == "--branch" else ""
        if len(args) == 4 and args[2] != "--branch":
            raise SystemExit(__doc__)
        print(loom_title(args[1], branch))
        return
    if len(args) > 1 or (args and args[0].startswith("-")):
        raise SystemExit(__doc__)
    print(from_gh(args[0] if args else None))


if __name__ == "__main__":
    main(sys.argv)
