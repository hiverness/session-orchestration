# Releasing a plugin change

Read this before your first commit on a plugin change, and before you install or reload a release.

1. `version` lives only in `plugins/<plugin>/.claude-plugin/plugin.json`, and a branch leaves it alone: the release
   workflow (`.github/workflows/release.yml`, running `.github/release.sh`) numbers each plugin from main's version
   when the change lands, one push at a time, so two branches never claim the same number, and tags each released
   plugin `<plugin>--v<version>` (pushed atomically with the release commit). Commit as
   `<plugin>: <what changed, in plain words>`; the release commit becomes `<plugin> <version>: <that text>`: the next
   minor, or the next patch when every commit of the change carries a `Release: patch` trailer
   (`git commit --trailer 'Release: patch'`). Weekly user-facing summaries of those per-merge releases go in
   `CHANGELOG.md`. A plugin's docs ship with its code, so they carry no "from the release
   after <feature>" note (`docs-lint.py` refuses one outside migrations.md, whose From column says it that way, never
   with a version that doesn't exist yet). A branch that bumped `version` in its last commit keeps that number.
   A change to what setup writes, or to where a project's files live, ships its migration: see "Adding a migration" in
   `plugins/session-orchestration/skills/setting-up-coordination/migrations.md`. A change to where coordinator files
   live, or to what is kept out of git, says in its doc and migration what is shared and what stays personal: other
   people may work in the project, with or without this plugin, and committing the shared files is a per-project
   choice.
2. Before committing, on your machine: `claude plugin validate plugins/<plugin>` and `./scrub-check.sh` (no personal or
   company names: examples use `PROJ-123`, paths `/home/u/…`), `./docs-lint.py` on a docs change (a rule in one doc only,
   flags the scripts have, links that resolve; its header says how to list a known hit in `docs-lint-allow.txt`). On a
   change to a `.ts` file also `tsc -p plugins/<plugin>` (`.claude/rules/typescript.md`: copy the generated types into a
   new worktree first) and one `claude plugin test plugins/<plugin>` (if it fails, compare with main before blaming your
   change).
   The shell suites are CI's, not a local step: about ten sessions share the machine, and suites run side by side fail
   on time limits. `test.yml` splits every tracked `*.test.sh` over parallel jobs (`.github/suites.sh`), on Ubuntu for a
   PR (about 6 minutes) and on Ubuntu and macOS for each push to `main`: no merge waits for a Mac, the install does
   (step 4). A release commit gets no `test` run: the landing it numbers had its own.
   Run locally only one section at a time (or one suite that has no sections), and only to:
   - show that a check you added or changed fails without your fix and passes with it;
   - reproduce a red CI job;
   - try code that macOS runs differently (bash 3.2, BSD tools: `.claude/rules/shell-tests.md`), since no PR runs there.

   Never locally: every suite of a folder, a whole `session-status.test.sh` or `approved-action.test.sh`,
   `session-status.test.sh`'s `move`, `init` and `config` sections (about 10 minutes), or `agy-run.test.sh` unless
   `agy-run` or the agy gate changed (it starts real workers on the AI Pro quota). A local run that fails only on a time
   limit proves nothing: let CI decide.
   Once the change is complete and in one commit, open the PR as a draft, so CI runs during the review (this repo's
   exception to a general "review before opening the PR" rule):
   1. push the branch, then `gh pr create --draft` (a draft gets the full PR run);
   2. the `/code-review high` you owe the PR (it runs no suite: say so in its arguments);
   3. fix what it found, run the checks above again, and push the fixes as the same one commit (step 3's force-push);
   4. wait for CI to be green on that last head: `gh pr checks <N> -R OWNER/REPO --watch --interval 60`, alone, as a
      background run. Only here does a session watch its own CI: the project's watcher wakes it on red, never on green.
      It can end early: `no checks reported` (the push is seconds old) means run it again a minute later. Go on only
      once a last `gh pr checks <N> -R OWNER/REPO` lists `shell (ubuntu-latest)` and `plugin` as passed;
   5. `gh pr ready <N> -R OWNER/REPO` (it starts no second run), then report.

   A draft is never reported as ready to merge, and nobody asks for its merge.
   A red PR run: `.claude/skills/diagnosing-a-red-ci-run`, fix, push again. The same check red a second time after your
   fix: stop pushing, reproduce it locally in its one section, and if that doesn't settle it report `blocked` with the
   run's link.

3. Land it through step 2's PR, out of draft: once the task is approved, `gh pr merge <N> -R OWNER/REPO --auto --rebase`
   (`mergeStateStatus` already `CLEAN`: `gh pr merge <N> -R OWNER/REPO --rebase`, no `--auto`, which gh refuses there;
   a refused merge leaves the relay usable while the PR stays open with no auto-merge).
   The steps below are one command on the same relay:
   `swarm land OWNER/REPO#N`, alone, in the background (worker.md "Posting and merging"); it ends with
   `merged and green: SHA` or what failed. The steps stay for a run lost midway and for landing by hand.
   In a coordinated session, approved means the coordinator's relay naming that PR (`merge OWNER/REPO#N`): send the
   done report first (`reply` with `done: pr` and `key`), then merge once the relay arrives. An approval in the start
   brief is the coordinator's to relay, not the session's to act on, and the approval hook refuses the merge before
   the relay; none comes: ask for it as worker.md's "Posting and merging" says.
   `main` takes only rebase merges of a branch green in CI; nothing pushes `main` by hand. A branch need not be up to
   date with `main`: each landing adds a release commit, so `BEHIND` is normal and GitHub rebases the branch as it
   merges. Once it is open, or its auto-merge is on, end the turn: the project's watcher wakes you on a red check, a
   conflict or the merge (worker.md; no coordinator: look once with `gh pr checks <N> -R OWNER/REPO` and
   `gh pr view <N> -R OWNER/REPO --json state,mergeStateStatus` when next prompted, each `gh` call alone in its own
   call). `BEHIND` needs nothing, only a conflict (`DIRTY`) does:
   `git fetch origin && git rebase origin/main`, then `git push --force-with-lease --force-if-includes origin <branch>` alone (the approval
   hook lets a session force-push its own open PR's branch in that one form; worker.md, "A PR event on your PR"). Auto-merge stays on and merges once CI
   is green. No merge queue, though this public organization repo could have one: `main` moves on every landing
   anyway (release.yml's release commit), and a queue would add a pre-merge CI run per PR to the run on `main` below.
   Since no PR is tested on top of the others, `test.yml` runs again on each push to `main`. `swarm land` waits for the
   run on your landing commit; landed by hand, look at it once when the merge wakes you (`gh pr view <N> -R OWNER/REPO --json mergeCommit` names it;
   `gh run list -R OWNER/REPO -w test -c <sha>` finds the run, listed a few seconds after the merge;
   `gh run view <id> -R OWNER/REPO --json status,conclusion` says how it stands). Still running: say so in your report
   and end the turn, since a `main` that stays red wakes the coordinator (`Red main:`). A job cancelled for want of a runner ("not
   acquired by Runner of type hosted") is rerun by itself on `main` (`rerun-runnerless.yml`, up to 3 times: wait for it, also when `swarm land` called the run red); still red after that, it is re-run with `gh run rerun <id> --failed` (denied in a background session: hand the user the command), not reported as a red main.
   A run cancelled with a later run of its workflow on `main` (the next push's release run took over): read that
   later run instead, since it covers your commit too. Red, with the run on the commit before yours green: your
   change broke `main` together with one that landed before it. Tell the coordinator, then fix it forward in a new PR
   through these same steps (`Release: patch`), or revert your commit that way when the fix isn't quick. Red before
   yours too: tell the coordinator; the fix is the session's whose landing turned it red first. Red in a `macos (N)` job
   only: your PR never ran on macOS, so take it as yours until the log says otherwise; no install passes it.
4. Install it: the project's coordinator runs the install once per release commit whose landing has green
   `macos (N)` jobs in its `test` run on `main` (until the user says otherwise), or a later landing's are green:
   `claude plugin update <plugin>@session-orchestration` once the marketplace source has the release commit, then it
   checks `installed_plugins.json` lists `<plugin>` at the new version. A worker's done report says "released", with
   no command handed to the user.
5. Reload. Running sessions pick up a new tool or hook after `/reload-plugins`: the coordinator calls
   session-orchestration's `reload_plugins` tool, which runs it in its own session when the turn ends (from
   0.27.1; a worker reloads the same way when messaged to). Restart a session where the new tool doesn't show.

## On the maintainer's machine

A machine with `~/bin/plugin-release` is the maintainer's; elsewhere skip this section. There the repo (`OWNER/REPO`) is
`hiverness/session-orchestration`, and the main checkout is the `session-orchestration` marketplace source, so the
installed plugin only changes once that checkout has the release commit.

- Step 3 runs each `gh` command alone in its own call: no wait loop or `$(…)` around it, which the approval hook
  refuses here.
- Step 4's install is `~/bin/plugin-release` (no argument), on this machine only: it fast-forwards the main checkout to
  the newest landing on origin/main whose macOS jobs on `main` are green and prints each newer one it holds back and why
  (red, unfinished, no run, or not numbered yet; a commit of only docs or manifests, a release commit too, that has no run waits
  for the landing below it), then updates every changed plugin in both accounts (`~/.claude` and
  `~/.claude-work`) and prints the installed versions. Since 2026-11-18, until the user says otherwise, the coordinator
  runs it itself, once per release commit on origin/main, checks the versions it prints and reloads; anything held back as
  unfinished: again once that run ends; as red: once its fix or rerun is green. A worker never
  hands `! plugin-release`: its done report says "released".
