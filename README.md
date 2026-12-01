# KS: KarmaSuite's Claude Code plugins

KarmaSuite's own plugins, on top of [Keel](https://github.com/Jassu225/keel)
(the phased workflow, the session board and the master session). Marketplace
`karmasuite`:

- **`ks-karmasuite`**: KarmaSuite's project profile for Keel: its remote, worktree recipe, rules, sources and knowledge base (`profile.json`), its format, lint and type-check hooks, its skills, the deploy command, the Slack templates, its two Neon connections and the guard that keeps production read-only. See `plugins/ks-karmasuite/README.md`.
- **`ks-suite`**: a bundle that installs `keel@keel`, `keel-board@keel` and `ks-karmasuite` in one go. See `plugins/ks-suite/README.md`.

## Install

In the KarmaSuite checkout (per project, never user-wide):

```bash
claude plugin marketplace add https://github.com/Jassu225/keel        # first: Claude does not add it by itself
claude plugin marketplace add https://github.com/karmasuite/ks
claude plugin install --scope local ks-suite@karmasuite
# then, in Claude: /keel:setup
```

Moving a Mac from the old KS plugins (`ks`, `ks-flow`): see Keel's
`docs/keel-split-plan.md`, steps 6–10, and `keel-setup migrate-from-ks`.
