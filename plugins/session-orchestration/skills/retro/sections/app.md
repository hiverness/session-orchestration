# Section: app

How the user uses the hivemind app. It runs only where `retro.sections` lists it: list it in the app's own project and
nowhere else, since its proposals are fixes in that repo and step 4's landed check reads that checkout.

## Gather

`app 7 > app.tsv 2> app.txt` and `app 30 > app30.tsv 2> app30.txt`. What each row kind holds: `retro.py`'s usage text.

Exit 2 with `unmeasured: WHY` in the `.txt` is no measurement: write that line in the report, never a zero. The `card`
and `feedback` rows printed before it still count. A `-`, and what a `partial:` or `not measured:` line names, isn't a
zero either: copy the line beside the rows it limits.

## Measure

Yardsticks, last run's beside each:

- `card`, per kind: answered, median and p90 wait, over 5 minutes; asked to seen (noticing) against seen to answer
  (deciding), which says where a wait went. Closed cards were never answered: count them apart.
- `unread`: median and p90 minutes a finished turn waited.
- `act`: the controls most used, and from `app30.tsv` the `never` and `unshown` ones. A proposal to remove or move a
  control needs that 30-day flag; `app.tsv` never carries it.
- `view`: attended minutes and bounces per view.
- `friction`: the rows that grew, `dead`, `rage`, `err` and `update-lag` first.
- `api`: failed calls and the slowest p90, per action.
- `release`: errors per day and page errors per visit, for each release. These two are the guards of every app proposal.
- `feedback`: how many entries, by view.
- The `size:` line in `app.txt`: both sizes. The day files are kept 180 days and `decisions.jsonl` whole, on the user's
  word to return to it if they get too big: when one has grown enough to matter (it slows the app or this command, or
  its growth will), ask the user again, with both runs' sizes, outside the ranked proposals.

Only the `user` column is the user's; `agent` is a session driving the app.

**Small numbers**: one person uses this app. A row with under 5 events, or a window with under 60 attended minutes
(the last line of `app.txt`; page rows only), gives its n and is not ranked on alone.

**Proposals** are project fixes in the app; one whose fix is in the plugin goes the plugin case way (SKILL.md, step 5).
Each ends with its `Check:` line, filled from this run's rows:

```
Section: app
Check: app.tsv · card permission · asked_seen_median_s · baseline B (n=N, rel SHA) → under T;
  guards: errors_per_day E, page_errors_per_visit P
```

- SHA is the one `app.txt` names on its `running:` line (after a rollback it isn't the last `release` row).
- A count (`over_5min`, `bounces`, a `friction` row) goes in as a rate, since the next window has another length: per
  day (over the sum of the `release` rows' `days`), or for `card` per answered card. Medians and shares go in as they are.
- The guards' baselines are over all releases of the window: the `errors` sum over the `days` sum, the `page_errors` sum
  over the `visits` sum.

## Last run's proposals

These are last run's ranked ones and the `Check:` lines its "Next run" carries.

**Landed** means the fix runs, not that it merged. Run `git -C <root> fetch -q origin` first (the app updates from its
own clone, so this checkout may lack the commits; the one write outside the replies folder this section makes). Then
find the first `release` row whose `rel` contains the PR's merge commit, `git -C <root> merge-base --is-ancestor MERGE
REL` (exit 0: it does; 1: it doesn't; anything else, or a `rel` of `dev` or `?`: "not checked", never "not landed").
No such release: "merged, not running". The `running:` release lacks it though an earlier one had it: "rolled back".

**Moved** compares the `Check:` row and column over the rows from that release on with the baseline:
`app 7 --since-rel REL > app-since-REL.tsv 2> app-since-REL.txt` (`app 30` when 7 days are too few). A `never` or
`unshown` flag needs 30 days there too: until that release has run so long, its verdict is `too few`.

| Verdict | When |
|---------|------|
| `moved` | the row reached its target; `moved, at a cost` when a guard rose |
| `not moved` | it didn't; the second time, propose to revert or rework it, ranked like any other |
| `too few` | the small-number rule on what could have happened (attended minutes, visits, answered cards), or unmeasured. A count that fell to 0, or whose row is gone, over enough of those is `moved` |

A guard is judged only once the fix's releases have run a day (`errors_per_day`) or had 5 visits
(`page_errors_per_visit`); before that, say "guard: too early".

Carry into "Next run", each with its `Check:` line and how many runs have judged it: `too few`, the first `not moved`,
"merged, not running" and "not checked".

## Nothing recorded gets published

The app's files hold recorded text (card inputs, the user's answers, feedback words, searches), and the repos may be
public. `retro.py app` leaves that text out: work from its output, and don't open the files for a quote. Recorded text
never goes into an issue, PR, commit, or feedback case or draft (`feedback.send` may send a case with no one reading
it first), nor into the report, whose proposals become those. Write control, view and action names, counts, times and
release shas; leave out role and project names, which `feedback` rows and a CSS path (`data-proj="…"`) can carry.
