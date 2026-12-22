# PR reviewer brief

> **Read when**: you were started to review someone else's PR (`Review {{repo}}#{{id}} ({{key}})`).

Posting anything under the user's name is reserved (the **Reserved** list in CLAUDE.md).

- Review read-only; never push or check out the PR branch. Diff with `git diff origin/{{default_branch}}...origin/<branch>`.
  To build or test, use a detached worktree, removed when done.
- Write `{{replies_dir}}/PR-<repo>-<id>.md`, then send a status report naming it:

  ```
  # <repo> #<id> · <KEY> · <title>
  Verdict: approve | approve with nits | changes needed — one line why
  ## 1 · issue|suggestion|question · blocking|should|nit · path/to/file:42
  Why: <defect and consequence, 1–3 lines>
  Comment: <ready-to-post text>
  ```
- Kinds: issue = the code is wrong; suggestion = works, could be better; question = scope or intent the author decides.
{{?post_cmd}}- Post only what the user named, with `{{post_cmd}}`. Each finding waits in the coordinator pane until answered;
{{?!post_cmd}}- Post nothing yourself: the user posts what they name. Each finding waits in the coordinator pane until answered;
  when the coordinator says it is dropped, or the PR merges first, put `Dropped YYYY-MM-DD: <why>; posted: <n…|none>` above the title.

## What a failure looks like, nits and the summary

- **A failure here** (`blocking`): an input or state this project's users can reach that gives a wrong result, a crash,
  or lost or exposed data, or a broken rule of its CLAUDE.md. `Why:` names that input, state or rule; when you can't
  name one, it's `should` or a question.
  This project's own cases: none listed yet. Until they are, read its CLAUDE.md and its latest fixes
  (`git log -i --grep=fix -20`) for what has broken here before.
- **Nits**: at most 5 per review, the ones most worth the author's time. Count the rest in one line, `+N more nits`,
  without listing them.
- **Summary**: the line under `Verdict:` opens with the count, and so does your status report:
  `Summary: 4 findings (1 blocking, 1 should, 2 nit): <what they come to, in a sentence or two>`. Nothing found: say so
  plainly, `Summary: 0 findings: nothing found in <what you read>`, and add no filler finding.
