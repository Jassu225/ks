# KS: KarmaSuite's Claude Code plugins

KarmaSuite's own plugins, on top of [Keel](https://github.com/Jassu225/keel)
(the phased workflow, the session board and the master session). Marketplace
`karmasuite`:

- **`ks-karmasuite`**: KarmaSuite's project profile for Keel: its remote, worktree recipe, rules, sources and knowledge base (`profile.json`), its format, lint and type-check hooks, its skills, the Slack templates, the Atlassian connection and the psql guard, in Claude Code and in Codex. See `plugins/ks-karmasuite/README.md`.
- **`ks-neon`**: KarmaSuite's two Neon connections, the guard that keeps production read-only, and the rules for using them, in Claude Code and in Codex. A plugin of its own because Codex asks for its hooks to be approved again after every release of the plugin that holds them. See `plugins/ks-neon/README.md`.
- **`ks-master`**: skills for KarmaSuite's keel master session only, in Claude Code and in Codex, loaded by its launcher and never installed. See `plugins/ks-master/README.md`.

## Install

On a new Mac, clone Keel anywhere and run its `init`:

```bash
git clone https://github.com/Jassu225/keel
keel/plugins/keel/init
```

It asks for the keel-board board to join, then for your projects: give it the
KarmaSuite checkout. The board brings KarmaSuite's plugin list with it, and
`keel setup sync` installs what the list names and switches it on in that
checkout only.

Which plugins KarmaSuite uses is that list, shared by every Mac:

```bash
keel project plugins list          # in the KarmaSuite checkout
```

With no shared board, or none that knows KarmaSuite yet, make the list yourself,
in the checkout:

```bash
for p in board browser grain linear messaging slack; do keel project plugins add keel-$p@keel; done
keel project plugins add ks-karmasuite@karmasuite --from https://github.com/karmasuite/ks
keel project plugins add ks-neon@karmasuite
keel setup sync
```

Moving a Mac from the old KS plugins (`ks`, `ks-flow`): see Keel's
`docs/keel-split-plan.md`, steps 6–10, and `keel-setup migrate-from-ks`.
