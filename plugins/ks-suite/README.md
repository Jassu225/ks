# ks-suite

A dependencies-only bundle: installing it installs and enables `keel@keel`,
`keel-board@keel` (from the Keel marketplace, https://github.com/Jassu225/keel)
and `ks-karmasuite` (KarmaSuite's project profile: its skills and Neon guard).
For a project that is not KarmaSuite, install `keel` on its own.

```bash
cd <your KarmaSuite checkout>            # per project, never user-wide
claude plugin marketplace add https://github.com/Jassu225/keel        # first: Claude does not add it by itself
claude plugin marketplace add https://github.com/karmasuite/ks
claude plugin install --scope local ks-suite@karmasuite
# then, in Claude: /keel:setup
```

`keel-master` and `keel-browser` are on-demand plugins and are never installed:
`claude-keel-master` and `claude-keel-test` load them for their own session only.
