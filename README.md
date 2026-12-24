# session-orchestration

A Claude Code plugin marketplace with two plugins:

- **session-orchestration**: run several Claude Code sessions in parallel with one coordinator session keeping track
  of them ([README](plugins/session-orchestration/README.md)). Installing it installs project-memory too.
- **project-memory**: what one session learns, the next one knows, with or without a coordinator: project memory, a
  `/graduate` pass into the docs, project friction cases, deferred tasks, and guards for background sessions
  ([README](plugins/project-memory/README.md)).

```
claude plugin marketplace add hiverness/session-orchestration
claude plugin install session-orchestration@session-orchestration   # or project-memory@session-orchestration alone
```

Background auto-update is off by default for third-party marketplaces in Claude Code. Turn it on in `/plugin` →
**Marketplaces** → `session-orchestration`, or update by hand:

```
claude plugin marketplace update session-orchestration
claude plugin update session-orchestration@session-orchestration
claude plugin update project-memory@session-orchestration
```

Each merged change bumps the plugin's `version` and tags `<plugin>--v<version>`. Weekly user-facing release notes live
in [CHANGELOG.md](CHANGELOG.md).

Installed from the old address, `vargroozzz/claude-plugins`? It no longer gets updates. Remove that marketplace in
`/plugin` → **Marketplaces** (this uninstalls its plugins), then run the two install commands above.

## Contributing

[LANDING.md](LANDING.md) has the release steps. Checks, all run by CI (`.github/workflows/test.yml`):

- every `*.test.sh` prints `ok`;
- `claude plugin test plugins/<plugin>` (the hooks module's `*.test.ts`; only a plugin with a hooks module, so not
  project-memory) and `claude plugin validate plugins/<plugin>` pass; neither needs a signed-in account;
- `tsc -p plugins/<plugin>` passes (a plugin with a `tsconfig.json`). Its types (`.claude-plugin/types/`, untracked) are written by Claude Code itself
  each time a session loads the plugin from a folder you own: add the marketplace from your clone
  (`claude plugin marketplace add ./`) and install the plugin from it; the next session writes them. CI can't, so
  it skips this one;
- `./scrub-check.sh` prints `ok`: no personal or company names in the tree. Its deny pattern isn't in the repo: put
  your own in `~/.config/scrub-deny` (one ERE line) or `SCRUB_DENY`; known hits go in `scrub-allow.txt`.

License: MIT (`LICENSE`).
