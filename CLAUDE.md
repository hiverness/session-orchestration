# session-orchestration

Changing a plugin, before your first commit: `claude plugin validate plugins/<plugin>`, `./scrub-check.sh`,
`./docs-lint.py` on a docs change, `tsc` and one `claude plugin test plugins/<plugin>` on a `.ts` change. Don't run the
shell suites on this machine: GitHub runs them all on the PR in about 6 minutes. Locally run one section at a time, only
to show that a check fails without your fix and passes with it, to reproduce a red CI job, or to try code macOS runs
differently. Once the change is complete and in one commit: push, `gh pr create --draft`, `/code-review high` while CI
runs (this repo's exception to "review before opening the PR"), push its fixes as the same one commit, wait
for green on that head (`gh pr checks <N> -R OWNER/REPO --watch --interval 60`, alone, in the background: nothing else
wakes you on green), `gh pr ready`, then report; a draft is never ready to merge.
Never bump `version`; commit as `<plugin>: <text>`. LANDING.md step 2 is this list's home (change both); when and why,
release numbering, landing, install and reload: `LANDING.md`, read before then.

Rules that load when you read or edit a matching file (read them first when you write one before reading any):
- `.claude/rules/instructions.md`: each always-on line carries its action, the doc keeps details (plugin docs,
  `SKILL.md`, `CLAUDE*.md`, `LANDING.md`, the rules, the reply card and brief).
- `.claude/rules/shell-tests.md`: what may run locally, how to pick the one section, and how to test time limits
  (`*.test.sh`, the scripts they test).
- `.claude/rules/typescript.md`: what `tsc` needs in a new worktree (`*.ts`, `tsconfig.json`).
- `.claude/rules/setup-migrations.md`: a change to what setup writes, or to where a project's files live, ships its migration (setting-up-coordination's
  `templates/**` and `SKILL.md`).
