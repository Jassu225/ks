#!/bin/bash
# Event `worktree-setup`, `after` (keel-plugin.json): runs in the NEW worktree,
# after keel's create-worktree has made it and copied the profile's `worktree.copy`
# list. Replaces the five inline `worktree.setup` commands of profile.json, same
# order, same failure semantics: the first FATAL step that fails stops the
# worktree setup (the worktree stays); the two `|| true` / `|| echo … skipping`
# steps never do.
#
# keel passes the merged project config as JSON on stdin (not needed here) and
# KEEL_PLUGIN_ROOT (this plugin's folder). Run from the worktree (cwd).
exec </dev/null
ROOT="${KEEL_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

step() { echo "Setup: $1" >&2; }

# 1. Delete the git-tracked files under .claude (the worktree gets them from git;
#    the checkout's own untracked .claude files are what must apply). FATAL.
#    The same script runs in the main checkout as `before`: a worktree has them
#    again from the branch it was made on.
step "strip-tracked-claude.sh"
"$ROOT/scripts/strip-tracked-claude.sh" || exit 1

# 2. Scripts copied in come without the executable bit. Never fatal.
step "chmod +x hack/* .scripts/*"
chmod +x hack/* .scripts/* 2>/dev/null || true

# 3. FATAL.
step "pnpm install"
pnpm install || exit 1

# 4. The workspace packages the apps import, built in this order. FATAL: the
#    first package that fails to build stops the setup.
for p in utils react-icons prisma react-hooks netsuite-restlet-get-transactions db-anonymizer; do
  echo "Building package: $p" >&2
  (cd "packages/$p" && pnpm build) || exit 1
done

# 5. Hypertune's generated client. Never fatal: a failure is reported and skipped.
step "pnpm hypertune:generate (apps/www)"
(cd apps/www && pnpm hypertune:generate) || echo 'Hypertune generate failed, skipping' >&2

exit 0
