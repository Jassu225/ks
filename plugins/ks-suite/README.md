# ks-suite

A dependencies-only bundle: installing it installs and enables `keel@keel`,
`keel-board@keel`, `keel-browser@keel`, `keel-messaging@keel` (from the Keel marketplace,
https://github.com/Jassu225/keel)
and `ks-karmasuite` (KarmaSuite's project profile: its skills and Neon guard).
For a project that is not KarmaSuite, install `keel` on its own.

```bash
cd <your KarmaSuite checkout>            # per project, never user-wide
claude plugin marketplace add https://github.com/Jassu225/keel        # first: Claude does not add it by itself
claude plugin marketplace add https://github.com/karmasuite/ks
claude plugin install --scope local ks-suite@karmasuite
# then, in Claude: /keel:setup
```

`keel-master` is an on-demand plugin and is never installed: `keel master start`
loads it for its own session only.
