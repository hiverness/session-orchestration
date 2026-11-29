# session-orchestration

Changing a plugin: read `LANDING.md` before your first commit (never bump `version`; commit as `<plugin>: <text>`).
It covers the version and commit message, the checks to run, then landing, install and reload.

Rules that load when you read or edit a matching file (read them first when you write one before reading any):
- `.claude/rules/shell-tests.md`: which `session-status.test.sh` sections to run (`*.test.sh`, the scripts it tests).
- `.claude/rules/instructions.md`: each always-on line carries its action, the doc keeps details (plugin docs, `SKILL.md`, `CLAUDE*.md`).
- `.claude/rules/typescript.md`: what `tsc` needs in a new worktree (`*.ts`, `tsconfig.json`).
