# CLAUDE.md

This repo holds KarmaSuite's own Claude Code plugins (marketplace `karmasuite`). Everything generic (the workflow, the board, the master session, setup) is Keel: https://github.com/Jassu225/keel. Never put anything generic here, and never put a KarmaSuite value or script into Keel.

- **`plugins/ks-karmasuite`**: KarmaSuite's profile and its own hooks, skills, commands and Slack templates. Nothing in it tests which project it is in: it behaves the same wherever it is switched on, and keeping it to KarmaSuite is done by switching it on only there. Keel reads only its `profile.json` (every field: Keel's `plugins/keel/scripts/README.md`, "Profiles").
- **`plugins/ks-master`**: KarmaSuite's skills for its keel master session only (the PR review from a Slack request). Never installed and never in ks-suite: the master's launcher loads it because ks-karmasuite's profile lists it (`master.plugins`).
- **`plugins/ks-suite`**: a dependencies-only bundle: `keel@keel`, `keel-board@keel`, `ks-karmasuite`. Cross-marketplace dependencies need `allowCrossMarketplaceDependenciesOn: ["keel"]` in `.claude-plugin/marketplace.json`; the Keel marketplace must be added before the install.

**Raise the version with every change other machines should get**, in the plugin's `.claude-plugin/plugin.json` and its `.claude-plugin/marketplace.json` entry (patch for fixes, minor for features): an installed plugin updates only when its version goes up.
