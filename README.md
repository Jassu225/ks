# KS: KarmaSuite's Claude Code plugins

KarmaSuite's own plugins, on top of [Keel](https://github.com/Jassu225/keel)
(the phased workflow, the session board and the master session). Marketplace
`karmasuite`:

- **`ks-karmasuite`**: KarmaSuite's project profile for Keel: its remote, worktree recipe, rules, sources and knowledge base (`profile.json`), its format, lint and type-check hooks, its skills, the deploy command, the Slack templates, its two Neon connections and the guard that keeps production read-only. See `plugins/ks-karmasuite/README.md`.
- **`ks-master`**: skills for KarmaSuite's keel master session only, loaded by its launcher and never installed. See `plugins/ks-master/README.md`.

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
keel setup sync
```

Moving a Mac from the old KS plugins (`ks`, `ks-flow`): see Keel's
`docs/keel-split-plan.md`, steps 6–10, and `keel-setup migrate-from-ks`.
