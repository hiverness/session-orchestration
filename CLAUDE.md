# session-orchestration

Changing a plugin, before your first commit: `claude plugin test plugins/<plugin>`, `claude plugin validate
plugins/<plugin>`, `./scrub-check.sh`, `./docs-lint.py` on a docs change, `tsc` on a `.ts` change. Once the change is complete and committed, start in the background every
`*.test.sh` in the folder of each file you changed (`agy-run.test.sh` only when `agy-run` or the agy gate changed), run `/code-review` meanwhile, edit nothing until the suites end, and open the PR once the review is done and the suites pass on the final code; never bump `version`; commit as `<plugin>: <text>`. LANDING.md step 2 is this list's
home (change both); when and why, release numbering, landing, install and reload: `LANDING.md`, read before then.

Rules that load when you read or edit a matching file (read them first when you write one before reading any):
- `.claude/rules/instructions.md`: each always-on line carries its action, the doc keeps details (plugin docs,
  `SKILL.md`, `CLAUDE*.md`, `LANDING.md`, the rules, the reply card and brief).
- `.claude/rules/shell-tests.md`: which `session-status.test.sh` and `approved-action.test.sh` sections to run
  (`*.test.sh`, the scripts they test).
- `.claude/rules/typescript.md`: what `tsc` needs in a new worktree (`*.ts`, `tsconfig.json`).
- `.claude/rules/setup-migrations.md`: a change to what setup writes, or to where a project's files live, ships its migration (setting-up-coordination's
  `templates/**` and `SKILL.md`).
