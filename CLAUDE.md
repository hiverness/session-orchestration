# session-orchestration

Changing a plugin, before your first commit: `claude plugin test plugins/<plugin>`, `claude plugin validate
plugins/<plugin>`, `./scrub-check.sh`, `./docs-lint.py` on a docs change, `tsc` on a `.ts` change, the `*.test.sh`
beside the files you changed; never bump `version`; commit as `<plugin>: <text>`. LANDING.md step 2 is this list's
home (change both); when and why, release numbering, landing, install and reload: `LANDING.md`, read before then.

Rules that load when you read or edit a matching file (read them first when you write one before reading any):
- `.claude/rules/shell-tests.md`: which `session-status.test.sh` sections to run (`*.test.sh`, the scripts it tests).
- `.claude/rules/typescript.md`: what `tsc` needs in a new worktree (`*.ts`, `tsconfig.json`).
