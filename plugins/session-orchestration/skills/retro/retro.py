#!/usr/bin/env python3 -I
"""Retro measurement over Claude Code transcripts. Read-only; prints short TSV rows, never transcript bodies.

usage: python3 -I retro.py [--until YYYY-MM-DDTHH:MM[:SS]] CMD [args] [--project ROOT|RX]
  --project (any command): read only the transcripts of one project: ROOT, a path (/, ~ or . first), keeps the
                                  sessions whose working directory is ROOT or under it (its worktrees too); else RX, a
                                  regex on the transcript's project folder name
  sessions [days=7]               one row per session: turns, peak context, compactions, tokens, USD, human msgs,
                                  denials, `!` handoffs, AskUserQuestion, tool errors, cross-session in/out, first prompt
  events [days=7]                 one row per event: deny (detail2: source/reasonType: the hook's or classifier's
                                  message, 160 chars), bang (a session suggests `! cmd`), ran (the user ran a
                                  `!` command), ask, err, bash (+ permission reasonType), self (admitted mistake),
                                  human, xmsg; snippets capped at 220 chars. Last column `test`: -p or dontAsk for
                                  a headless test session (leave those out of refusal counts), else empty. stderr:
                                  `noverdict` (denials whose classifier gave no verdict, by cause: a hook changed the
                                  call's input, another call in the response was changed, the response ended first);
                                  `noverdict_hook` (the first two causes by the hook whose recorded output changed that
                                  input, or `can't tell`)
  context [days=7] [split_iso] [project_rx]  context per request (avg, median, >200K and excess, base median) for
                                  all, since split, and matching projects; `over` rows per session; `fork` rows; an
                                  image in a `result` row is sized by its tokens (2.6 bytes each), not its base64
  units [days=7] [--merge|--done|--post RX] [--merged FILE] [--prs FILE [--repo OWNER/REPO]] [--keys FILE]  merged PRs,
                                  finished tickets, review posts (not --parent-id replies) whose command ran, one row each; USD per unit on stderr (a merge:
                                  per_claude_merge, over the merges no Gemini run made).
                                  Session `gemini`: a PR a Gemini run's report says it merged. Session `host`: one merged
                                  by someone else, from --merged (the adapter's `yesterday EPOCH KEY…` output, the
                                  sessions' keys) or --prs (the host's PR list: number, headRefName, mergedAt,
                                  isCrossRepository; a branch named after a session or its key). stderr counts each:
                                  merge_gemini, merge_host, merge_ran (a session ran it). --keys: also write the sessions' task keys to FILE, one line, for `yesterday`.
                                  With --project ROOT (or, run from ROOT, its transcript folder's name) whose config has
                                  neither tracker nor host, no regex or list passed and
                                  no merge or finished ticket found: a `stand-in` row per task whose session ran
                                  `git commit` (not one a script or a subagent ran), and their count on stderr
  waits [days=7] [min=5]          tool calls whose result came back >= min minutes later (prompts, hangs); `sleep`
                                  marks one the machine slept through half of (pmset -g log: a Sleep to the next full
                                  Wake) or, before that log starts, one ending in the same minute in 3+ sessions; totals
                                  on stderr
  tools [days=7] [--session PREFIX]  one row per main-thread tool call started in the window (of the sessions whose id
                                  or a name starts with PREFIX): start, seconds to its result, outcome (ok, err, deny:
                                  its permissionDecision rejected it; open: no result by the window's end), that
                                  decision's decision, source, reasonType, reasonCode, classifierCategory, clicked, input
                                  80 chars. clicked (waits too): `yes` when the user answered a prompt; a user_permanent
                                  source with reasonType rule is an allow rule that let the call through, no prompt
  bgtasks REGEX [days=7]            background Bash launches vs. their completion notices (SILENT = died with
                                  its session); totals on stderr
  replies [days=7]                task sessions idle > 6 h that never wrote replies/<KEY>* (by hand, or the reply
                                  tool's report with that key: lost reports); the key without the project's prefix,
                                  its project's sessions' writes during its life and a successor's (Supersedes:) count; last
                                  column: the file expected. stderr: totals, and each session counted as `report`, not
                                  lost: its prompt asks for no reply, and all it wrote in the project is .md or .html
                                  files it created (an edit of an older one leaves it lost)
  cases --project ROOT            ROOT's open friction cases (feedback list --project), most seen first: times seen,
                                  changed (the day and commit of the named file's last change when that is on or after
                                  the last day the case was seen, else `no`; `unknown`: it names no file of ROOT),
                                  where, path, title. Reads ROOT's checkout as it is: a fix not pulled doesn't show
  waste DIR [days=7]              the waste counts of a retro folder's sessions/events/waits/usage.tsv (each
                                  optional) and the denial log: spend totals, denials by class and their retries,
                                  hook blocks (on landing commands too), `!` handoffs, waits by class, relayed
                                  approvals verified/rejected (by reason, per session), edits refused as unread
                                  (and the calls each cost), self-handovers before any edit (their tokens), usage faults
  merges DIR PRS_JSON [days=7] [OWNER/REPO] [RUNS_JSON]
                                  DIR/units.tsv's merge rows against the host's PR list (number, createdAt, mergedAt):
                                  distinct, duplicate, not merged, merge command -> merged, open -> merged, session
                                  start -> merge command, the host's merged/opened in the window, Claude $ per
                                  Claude-merged PR (with OWNER/REPO, of the sessions started in REPO's folder), Gemini
                                  apart (merges, runs, pool %, the Claude $ of reviewing and coordinating it); then a
                                  `quality` row per merged PR: #N, the merging session's kind (host, gemini, unknown), CI runs
                                  failed between open and merge, CI flakes (re-runs that passed), first-try green 1/0,
                                  review rounds sent back (CHANGES_REQUESTED, or review-REPO-N-rK sessions'
                                  rounds past the first, with OWNER/REPO), follow-up PRs (same branch later, or fixes/reverts/follow-up next to #N); `-`
                                  when none or unmeasured. PRS_JSON adds headRefName, isCrossRepository, reviews, title,
                                  body; RUNS_JSON: headBranch, conclusion, attempt, createdAt. A `quality KIND n=…` line
                                  per kind ends with the merging sessions' median $ per PR they merged.
                                  --json: one object instead, {totals, gemini (or null), quality: [per PR], kinds: [per
                                  kind]}, null for unmeasured (../../fixtures/merges.json)
  spend [days=7] DIR              where the window's spend went, as Markdown: by account, project, session, kind,
                                  model, trigger and context size; rebuilds of big contexts, wakes, test runs, gh
                                  calls and why they failed, handovers (--handover, a coordinator's --successor). Writes
                                  DIR/spend-{req,sess,wakes,ev}.tsv first
  injections [--since D] [--until D]  the "read DOC when EVENT" pointers doc-inject.sh and posting_rules cover, per
                                  context, sessions split by start at their install (2026-12-11T19:15; --since
                                  defaults 28 days before it, --until to now): `coverage` rows (arose, read, covered =
                                  read or injected; relays by prompt vs mid-turn), `outcome` rows (repeat denials,
                                  --body-file posts, relay failures, hand-written relays, pane repeats) by covered or
                                  not, gated calls blocked only because the hook timed out (never a denial), relays the worker's hook rejected by cohort, `bytes` injected per doc, and a
                                  `gate` row per doc for the docs cleanup's pointer cuts (wait: < 7 days or n < 30;
                                  wait: no baseline; fail; pass)
  triggers SESSION_PREFIX|NAME [days=7]     a session's wakes, requests and USD by trigger: human/xmsg/bgtask/cron/other;
                                  a NAME sums every session that held it, NAME-next or NAME-prev-K
  usage [days=30]                 one row per plugin feature (pane button, tool, skill, doc, swarm command,
                                  config key; with --project ROOT each project-skill of ROOT's .claude/skills, loaded
                                  by the Skill tool or its slash command): uses in the window, first seen, `unused` when 0 uses all window;
                                  presses from the local usage log (telemetry=local or full), which it trims to 180
                                  days; with telemetry=full (the default) also one row per fault the log holds
                                  (block, refuse, relay, wake, error: what [at] [n], counted, first_seen `-`)
  app [days=7] [--state DIR] [--since-rel SHA]
                                  how the user uses the hivemind app, from its own files: the day files of
                                  ${XDG_STATE_HOME:-~/.local/state}/session-orchestration/app/, DIR/decisions.jsonl (DIR:
                                  $HIVEMIND_STATE, else ~/.local/state/hivemind; another DIR has its own app/) and
                                  the projects' replies/ui-feedback.md (another DIR: only DIR/replies/, where dev/fake.ts
                                  puts it; a scratch server without HIVEMIND_REPLIES files it in the project's). Per kind a `#KIND` header, then its rows:
                                  act (a control's visits shown and used; over 30 unbroken days, nothing deleted, `never`
                                  used, `unshown` though every release of the window had it),
                                  view, card (waits, split at first seen; `all` first), unread, friction, api, release,
                                  feedback (where, not the words). `-` is unmeasured. --since-rel: only from that
                                  release's first start on, without a rollback's time. --project doesn't narrow it: the
                                  app spans projects. stderr: the files' sizes, the release running
                                  at the end, gaps, totals. No day files, a newer schema, or no row or only a pause in the window: `unmeasured: WHY`, exit 2, after the
                                  card and feedback rows, which don't need them
  chunks [days=7] [--session PREFIX]  one row per chunk (first prompt `Chunk: KEY/N`, successors joined through
                                  Supersedes: and summed) or per session whose id or a name starts with PREFIX: kind/model/effort, est, act growth
                                  (K), peak, cache read, out, USD, turns, compactions, handoff (none|before|after a
                                  compaction), minutes; then a `ratio` line per kind (median act/est, last 20) and
                                  an `escalations` line (chunk handovers with --escalate in the window, when any)
  kinds [days=7]                  per kind/model/effort of the usage log's start lines (swarm model pick KIND NAME),
                                  joined to sessions by hashed name and their successors (or agy/NAME.meta for Gemini
                                  runs; `gemini-…>opus`: no run started and a Claude session did the work): starts,
                                  joined, USD (sum, median; `-` for flat-pool agy runs), share reaching `reply … done`
                                  (coordinator app: a turn's last message with a line `done`; agy: report first line
                                  `· merged` or `· done`), handovers, nudges
                                  (agy: sends in its transcript), median minutes to done, escalations, median advisor
                                  calls per start and their USD (subagents' too), fallback (starts from a model list
                                  with alt > 0; `-` for single-value starts), and pool_pct (median Gemini weekly
                                  percent change u1 - u0 for non-overlapping agy runs; `~` when overlapping, `-` for
                                  Claude or unmeasured); a sized start (--kind build:L) groups as build:L, one with an
                                  advisor (plan.advisor.KIND) as build+fable. No usage log, or one starting after the
                                  window's end: `unmeasured: WHY` on stderr, exit 2 (chunks says it too, and goes on).
                                  --json: {unmeasured: WHY or null, rows: [one object per row, by column name]}, null
                                  for `-`, exit 0
                                  With --project, starts joined only to other projects' sessions are left out
  marks [days=28]                 per model id (as handoff.models keys it), non-coordinator sessions: sessions, USD,
                                  peak context (median, p90), soft and hard context-watch hits, growth per request
                                  (median, mean); successors of a `--handover --self`: count, first context B,
                                  re-read R to the first edit, and the cheapest mark B + R + sqrt(R^2 + 2R(B + g*r))
                                  (g the mean growth, r cache write/read price), to set handoff.models.MODEL by
  trial [days=28]                the planner trial's arms side by side (tasks with a chunk session vs the rest):
                                  units, median USD and tokens per unit, peak, compactions, handoffs, /code-review
                                  findings and runs per unit, step-ins per unit
  splits [days=90]                the split trial: one row per task that ran as two parts after `--plan --check` said
                                  `split: yes`: minutes from start to the PR, both parts' USD up to it, the minutes one
                                  session would have taken (an estimate) and how much sooner, seam findings; medians, the
                                  design's replay, and from 5 splits on `recommend: keep|remove`
  handoff [days=28]               one row per coordinator handoff entry (config pending.file, else the state folder's
                                  pending.md; open and archived; an entry with no history: from its line, rewordings -):
                                  wait, blocker bucket, rewordings, rounds, reason, detail/history bytes, reads of
                                  its files in the window (tokens, sessions); stderr: totals, wait per bucket, and
                                  entries whose history a session read against the rest
  start [days=7]                  one row per coordinator started in the window: its entrypoint, Start's requests, context
                                  at the first request (base) and after Start, Start's increment, and its tokens by
                                  part (skill, coord_docs, feature_docs, project_docs, schemas, status, rest), the
                                  injected Start context's tokens (in base) and its start_ctx (the hook's Start context: injected, cancelled, none); then the
                                  medians, per entrypoint too, the targets, and means per Start: `rest LABEL tokens` by
                                  tool call, hook text, messages and model output; `calls LABEL calls requests`
  loads [days=7]                  one row per session kind (sessions started in the window): messages (mid-turn too),
                                  skill loads and re-injects, worker.md reads, reply cards, SendMessage and reply
                                  schema loads and calls, median tokens of a skill load, a card and a reply schema
  reads [days=7]                  one row per Markdown doc Read returned: reads, whole re-reads since the last
                                  compaction, first-send tokens, tokens carried (re-sent on later requests until a
                                  compaction) split edited/ref (the session edited it or not) and coord/other, most
                                  carried first, a `total` row; totals and the carried share of cache reads on stderr
  search TEXT [days=7]            one line per hit of TEXT in prompts, cross-session messages and sessions' own text:
                                  NAME (ID8) · date · who: snippet, masked (emails, credentials, long opaque strings)
                                  and capped at 220 chars; 3 a session, 30 in all (swarm session search)
  sections SCOPE [NAME…]          the report sections a SCOPE run (project or plugin) writes, one per line, in order:
                                  NAMEs (config retro.sections) keep only those; one the scope lacks is named on stderr;
                                  `app` only when a NAME asks for it
  sections --groups SCOPE [NAME…] the same sections as a group plan, one `GROUP: SECTION…` line per group with any
                                  (config retro.groups, else GROUPS), then `writer: SECTION…` for those no group lists
  writer DIR [--file [K…]]        a split run's writer, from DIR's run.json and sections/: each group's state, then
                                  `## Section` + `no data: WHY` for every section of a failed group or a missing one
                                  (no status or no sections/G.md: names its session id), then the feedback drafts
                                  (`feedback add …` lines in sections/*.md), numbered, exact repeats dropped. --file
                                  files drafts K… (all with none) by ../orchestrating-sessions/feedback: one whose open
                                  case has its title gets `feedback seen` on it instead, one only like an open case
                                  is left to the writer; prints `filed|seen K PATH` or `similar K: PATH…`, and keeps
                                  DIR/filed.tsv so a rerun files nothing twice
  html IN.md OUT.html             Markdown report -> self-contained HTML

Transcripts: <account>/projects/*/*.jsonl for every account dir ($CLAUDE_CONFIG_DIR, ~/.claude, ~/.claude-*),
each distinct projects/ tree once (accounts that share one through a symlink are read once).
The window is the `days` before --until (UTC, default now): rerun an old window with --until.
Cost prices each request at its model's list rates (USD/Mtok in, out, cache read, 1-hour cache write: opus 5,25,0.5,10,
opus 5.5 and 5.6 4,20,0.2,8,
sonnet 3,15,0.3,6, sonnet 5 2,10,0.2,4, sonnet 5.5 and 5.6 2,10,0.1,4, haiku 1,5,0.1,2, haiku 5.5 0.1,0.5,0.01,0.2 (its >100K tier left out),
fable and mythos 5.2 8,40,0.2,16, 5.1 10,50,0.25,20, 5 10,50,1,20, older opus 4/4.1 and haiku 3/3.5 at theirs; any other model as
opus; 5-minute cache writes at 1.25x input); env RATES="in,out,cr,cw" prices every model alike. A request's advisor calls
(usage.iterations of type advisor_message, left out of its totals) are added at the advisor model's rates.
Every output with USD names its price table, `rates` and a hash of it (`unknown`: a sessions.tsv from before the stamp).
Two totals compare only when it is the same: else rerun the older window with --until.
Fast-mode rates are left out: a fast request is priced at its model's standard rates.
"""
import base64, bisect, calendar, collections, csv, glob, hashlib, html, json, mimetypes, os, re, statistics, sys, time
from datetime import datetime, timezone

# Model id pattern -> list rates, first match wins: older generations before their family.
# shortcut: unknown models are priced as opus; add a row when their list rate is known.
# Opus and Sonnet 5.5 and 5.6 read at 0.05x input, Fable and Mythos 5.1 and 5.2 at 0.025x (platform.claude.com pricing, read 2026-12-22).
# shortcut: Haiku 5.5's prompts over 100K pay 5x on everything; priced at the base tier until haiku sessions run that long often
RATES = [(r"opus-4-(?:1-)?2025|3-opus", (15, 75, 1.5, 30)), (r"3-5-haiku", (0.8, 4, 0.08, 1.6)),
         (r"3-haiku", (0.25, 1.25, 0.03, 0.5)), (r"opus-5-[56]", (4, 20, 0.2, 8)), (r"opus", (5, 25, 0.5, 10)),
         (r"sonnet-5-[56]", (2, 10, 0.1, 4)), (r"sonnet-5", (2, 10, 0.2, 4)),
         (r"sonnet", (3, 15, 0.3, 6)), (r"haiku-5-5", (0.1, 0.5, 0.01, 0.2)),
         (r"haiku", (1, 5, 0.1, 2)), (r"(?:fable|mythos)-5-1(?!\d)", (10, 50, 0.25, 20)),
         (r"(?:fable|mythos)-5(?!-\d(?!\d))", (10, 50, 1, 20)),   # 5 itself, dated or not: no minor version follows
         (r"fable|mythos-5", (8, 40, 0.2, 16))]
RATES_ALL = tuple(map(float, os.environ["RATES"].split(","))) if os.environ.get("RATES") else None
RATES_ID = hashlib.sha256(repr(RATES_ALL or RATES).encode()).hexdigest()[:8]   # names the table in every $ output
HOME = os.path.expanduser("~")
P = lambda s: datetime.fromisoformat(s.replace("Z", "+00:00"))
END = time.time()
JSON = False   # --json: kinds and merges print one JSON object in place of their lines


def window(days):
    global CUT, CUT_ISO, END_ISO
    CUT = END - float(days) * 86400
    CUT_ISO = time.strftime("%Y-%m-%dT%H:%M", time.gmtime(CUT))
    END_ISO = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(END))


def out_of(ts):
    """A timestamped line outside the window. Lines without a timestamp always count."""
    return bool(ts) and (ts < CUT_ISO or ts[:19] > END_ISO)


def roots():
    seen = []
    for d in [os.environ.get("CLAUDE_CONFIG_DIR") or f"{HOME}/.claude", f"{HOME}/.claude"] + sorted(glob.glob(f"{HOME}/.claude-*")):
        p = os.path.realpath(os.path.join(os.path.expanduser(d), "projects"))
        if os.path.isdir(p) and p not in seen:
            seen.append(p)
    return seen


PROJECT = None  # --project's test on a transcript path; None reads every project
PROJECT_ROOT = None  # --project's test on an absolute project root (agy meta.root)


def former_roots(root):
    """The paths ROOT had before it moved (swarm init moved records them in its state folder's setup.json)."""
    f = os.path.join(STATE, "projects", re.sub(r"[^A-Za-z0-9]", "-", root), "setup.json")
    try:
        rs = json.load(open(f)).get("former_roots") or []
    except (OSError, ValueError, AttributeError):
        return []
    return [r.rstrip("/") for r in rs if isinstance(r, str) and r.startswith("/")]


def project_filter(arg):
    """--project's value as a test on a transcript. A path: the session's first `cwd` is the root or under it (as typed
    or resolved: a symlinked root, or a path it had before a move, its former_roots), its folder named after one of those (Claude Code makes every non-alphanumeric
    character a dash); a transcript with no cwd keeps its folder named exactly so, or a dot folder's (`--`) under it.
    Anything else: a regex on the folder name."""
    if arg[:1] not in "/~.":
        rx = re.compile(arg)
        return lambda f: bool(rx.search(os.path.basename(os.path.dirname(f))))
    rs = {os.path.abspath(os.path.expanduser(arg)), os.path.realpath(os.path.expanduser(arg))}
    rs |= set(former_roots(os.path.realpath(os.path.expanduser(arg))))
    enc = tuple(re.sub(r"[^A-Za-z0-9]", "-", r) for r in rs)

    def keep(f):
        d = os.path.basename(os.path.dirname(f))
        if not d.startswith(enc):
            return False
        cwd = first_cwd(f)
        if cwd is None:
            return any(d == e or d.startswith(e + "--") for e in enc)
        return any(cwd == r or cwd.startswith(r.rstrip("/") + "/") for r in rs)
    return keep


def first_cwd(f):
    """The folder transcript F's session started in, or None."""
    return next((o["cwd"] for _, o in lines(f) if isinstance(o, dict) and isinstance(o.get("cwd"), str)), None)


def project_root_filter(arg):
    """--project's value as a test on a project root path (agy NAME.meta's root)."""
    if arg[:1] not in "/~.":
        rx = re.compile(arg)
        return lambda root: bool(root and rx.search(re.sub(r"[^A-Za-z0-9]", "-", root)))
    rs = {os.path.abspath(os.path.expanduser(arg)), os.path.realpath(os.path.expanduser(arg))}
    rs |= set(former_roots(os.path.realpath(os.path.expanduser(arg))))
    return lambda root: bool(root) and any(x == r or x.startswith(r.rstrip("/") + "/")
                                           for x in (root, os.path.realpath(root)) for r in rs)


def transcripts(every=False):
    """The window's main transcripts, oldest first, so a fork's copied history counts in its parent (copied())."""
    fs = [f for r in roots() for f in glob.glob(f"{r}/*/*.jsonl")
          if os.path.getmtime(f) >= CUT and (every or not PROJECT or PROJECT(f))]
    # shortcut: where the OS keeps no birth time (Linux) mtime orders them, so a parent written after its fork's
    # start loses the copied part to the fork (totals stay right); upgrade if retro runs off macOS
    yield from sorted(fs, key=lambda f: getattr(os.stat(f), "st_birthtime", os.path.getmtime(f)))


def copied(o, done, mine):
    """Whether line O is history copied from a transcript read earlier (its uuid is in DONE: a forked session or a
    fork subagent); a line of its own goes into MINE, which the caller adds to DONE once the file is read."""
    u = o.get("uuid")
    if u in done:
        return True
    if u:
        mine.add(u)
    return False


def sub_requests(f, done):
    """Main transcript F's subagents (F/subagents/*.jsonl), each as (its path, {request id: dict(ts, u, model,
    effort)}): every request once at its final usage, lines copied from an earlier transcript left out. Adds their
    uuids to DONE."""
    out = []
    for sf in sorted(glob.glob(f"{f[:-6]}/subagents/*.jsonl")):
        reqs, mine = {}, set()
        for _, o in lines(sf):
            if not isinstance(o, dict) or copied(o, done, mine) or o.get("type") != "assistant":
                continue
            m = o.get("message") or {}
            rid, u = o.get("requestId") or m.get("id"), m.get("usage") or {}
            if m.get("model") == "<synthetic>" or not rid or not u:
                continue
            r = reqs.setdefault(rid, dict(ts=(o.get("timestamp") or "")[:19], u=u, model=m.get("model") or "", effort=o.get("effort") or ""))
            if u.get("output_tokens", 0) >= r["u"].get("output_tokens", 0):
                r["u"] = u   # a request's lines repeat its usage as it streams: the most output is the final one
        done |= mine
        out.append((sf, reqs))
    return out


def lines(f):
    """F's lines as (text, object). An `api-request-blob` is left out: it repeats earlier messages with no timestamp, so
    it would count twice and pass any window."""
    for line in open(f, errors="replace"):
        try:
            o = json.loads(line)
        except Exception:
            continue
        if not isinstance(o, dict) or o.get("type") != "api-request-blob":
            yield line, o


def usd(i, o, cr, cw, model=""):
    r_in, r_out, r_cr, r_cw = RATES_ALL or next((r for rx, r in RATES if re.search(rx, str(model or ""))), dict(RATES)["opus"])
    return (i * r_in + o * r_out + cr * r_cr + cw * r_cw) / 1e6


def rates_of(rows):
    """The price table(s) that sessions.tsv ROWS were made with, which may not be this script's."""
    return ",".join(sorted({r.get("rates") or "unknown" for r in rows})) or "-"


def brief_key(first):
    """The task key a first prompt names, or "": `Session task: KEY` (trailing punctuation dropped), or a brief starting
    `Work on NAME:`, `Work on PROJ-123` or `Task PROJ-123 (KIND)`."""
    mark = lambda rx: (re.search(rx, first, re.M) or [None, ""])[1]
    # retro-run's `retro run, scope S` is task retro-S, as context-watch keys it (its successor's marker says so)
    rs = mark(r"^Session task: retro run, scope ([a-z]+)")
    # a name has a dash (`Work on this: …` is prose) and opens the prompt (a quoted brief doesn't); PROJ-123-x stays
    # PROJ-123, as lib.sh first_key and so a successor's brief have it
    return rs and "retro-" + rs or mark(r"^Session task: ([\w./-]*\w)") or mark(r"^(?:Work on|Task) ([A-Z][A-Z0-9]*-\d+)\b") or \
        mark(r"\A\s*Work on (?=\S*-)([\w./-]*\w):(?=\s|\Z)") or mark(r"^(?:Work on|Task) ([A-Za-z][\w]*-\d+)\b")


def req_tokens(u):
    """A request's usage as usd's (in, out, cache read, cache write). Cache write is priced at the 1-hour rate (2x input),
    so 5-minute writes (1.25x input), when the usage splits them out, count as 0.625 of a token each."""
    split = u.get("cache_creation") or {}
    w5 = split.get("ephemeral_5m_input_tokens", 0)
    cw = u.get("cache_creation_input_tokens", w5 + split.get("ephemeral_1h_input_tokens", 0))
    return (u.get("input_tokens", 0), u.get("output_tokens", 0), u.get("cache_read_input_tokens", 0),
            cw - min(w5, cw) * 0.375)   # the 5-minute split is part of the total: a zero total writes nothing


def advisor(u):
    """A request's advisor calls as (calls, USD): its usage.iterations of type advisor_message, each a read of the
    transcript at the advisor model's rates, which the request's own token totals leave out."""
    its = [x for x in u.get("iterations") or [] if isinstance(x, dict) and x.get("type") == "advisor_message"]
    return len(its), sum(usd(*req_tokens(x), x.get("model")) for x in its)


def ctx_of(u):
    """A request's context: input + cache read + cache write of its last message iteration when it has iterations (the
    totals add up each one an advisor call splits the turn into), else of the whole usage."""
    its = [x for x in u.get("iterations") or [] if isinstance(x, dict) and x.get("type") == "message"]
    x = its[-1] if its else u
    return x.get("input_tokens", 0) + x.get("cache_read_input_tokens", 0) + x.get("cache_creation_input_tokens", 0)


def req_usd(u, model):
    """A request's cost: its own tokens at MODEL's rates plus its advisor calls."""
    return usd(*req_tokens(u), model) + advisor(u)[1]


def clicked(pd):
    """`yes` when the user answered this permissionDecision's prompt. An allow rule in their settings also has a user_*
    source (user_permanent), with reasonType rule: nobody was asked."""
    return "yes" if str(pd.get("source") or "").startswith("user") and pd.get("reasonType") != "rule" else ""


def clip(s, n=220):
    return re.sub(r"\s+", " ", str(s))[:n]


def sessions(days=7):
    window(days)
    home_enc = re.sub(r"[^A-Za-z0-9]", "-", HOME) + "-"
    print("project\tsession\tname\tstart\tend\tturns\tpeak_ctx\tcompacts\tout_tok\tcache_write\tcache_read\tusd\thuman_msgs\tdenials\tbang_cmds\tasks\ttool_errs\txmsg_in\tsendmsg\tfirst_prompt\trates")
    done = set()
    for f in transcripts():
        seen, peak, comp, out, cw, cr, inp, cost = set(), 0, 0, 0, 0, 0, 0, 0.0
        human = den = bang = asks = errs = xin = sm = 0
        name, first, ts, mine = "", "", [], set()
        for _, o in lines(f):
            t = o.get("type")
            if out_of(o.get("timestamp")) or copied(o, done, mine):
                continue  # only activity inside the window, and not a fork's copy of its parent's
            if o.get("timestamp"):
                ts.append(o["timestamp"])
            if t == "agent-name":
                name = o.get("agentName") or name
            if t == "system" and o.get("subtype") == "compact_boundary":
                comp += 1
            pd = o.get("permissionDecision") or {}
            if pd.get("decision") == "reject":
                den += 1
            m = o.get("message") or {}
            c = m.get("content")
            if t == "assistant" and not o.get("isSidechain"):
                u = m.get("usage") or {}
                rid = o.get("requestId")
                if rid and rid not in seen:
                    seen.add(rid)
                    ctx = ctx_of(u)
                    peak = max(peak, ctx)
                    cost += req_usd(u, m.get("model"))
                    out += u.get("output_tokens", 0); cw += u.get("cache_creation_input_tokens", 0)
                    cr += u.get("cache_read_input_tokens", 0); inp += u.get("input_tokens", 0)
                for b in c if isinstance(c, list) else []:
                    if b.get("type") == "text" and re.search(r"`! [a-z~/]", b.get("text", "")):
                        bang += 1
                    if b.get("type") == "tool_use":
                        if b.get("name") == "AskUserQuestion": asks += 1
                        if b.get("name") in ("SendMessage", "mcp__session-orchestration__reply"): sm += 1
            if t == "user" and not o.get("isSidechain"):
                if isinstance(c, str):
                    txt = c
                elif isinstance(c, list):
                    txt = " ".join(b.get("text", "") for b in c if b.get("type") == "text")
                    errs += sum(1 for b in c if b.get("type") == "tool_result" and b.get("is_error"))
                else:
                    txt = ""
                if "cross-session-message" in txt:
                    xin += 1
                elif txt and not o.get("toolUseResult") and not txt.startswith("<") and not o.get("isMeta"):
                    human += 1
                    if not first:
                        first = re.sub(r"\s+", " ", txt)[:100]
        done |= mine
        for _, reqs in sub_requests(f, done):   # tokens and usd count subagents' requests too; turns and peak_ctx don't
            for r in reqs.values():
                if not out_of(r["ts"]):
                    u = r["u"]
                    cost += req_usd(u, r["model"])
                    out += u.get("output_tokens", 0); cw += u.get("cache_creation_input_tokens", 0)
                    cr += u.get("cache_read_input_tokens", 0); inp += u.get("input_tokens", 0)
        if not seen:
            continue
        proj = os.path.basename(os.path.dirname(f)).replace(home_enc, "")
        sid = os.path.basename(f)[:8]
        print("\t".join(map(str, [proj[-45:], sid, name, min(ts)[:16], max(ts)[:16], len(seen), peak, comp, out, cw, cr,
                                  round(cost, 2), human, den, bang, asks, errs, xin, sm, first.replace("\t", " "), RATES_ID])))


SELF = re.compile(r"\b(I was wrong|my mistake|I retract|retracting|I misread|that was wrong|I got that wrong|correction:|I stand corrected|wrongly (said|claimed)|I (incorrectly|wrongly))\b", re.I)


# A no-verdict denial's cause, from the classifier's text: the first that matches; else `other`.
NOVERDICT = [("hook_changed", "a hook changed this call's input"), ("sibling_changed", "another call in this response was changed"),
             ("ended", "response ended before its verdict")]


def events(days=7):
    window(days)
    nv = dict.fromkeys([k for k, _ in NOVERDICT] + ["other"], 0)
    by_hook = collections.defaultdict(collections.Counter)   # the hooks that changed an input -> their denials by cause
    print("session\tts\tkind\tdetail\tdetail2\ttest")
    done = set()
    for f in transcripts():
        sid = os.path.basename(f)[:8]
        test = headless(f)
        uses, mine = {}, set()  # tool_use_id -> (name, input)
        rsp, rewrote, unsure = {}, {}, []   # tool_use_id -> its response; -> the hooks that changed its input; (id, cause) denied
        for _, o in lines(f):
            cp = copied(o, done, mine)   # read for its calls (a result of the fork's own may answer one), never counted
            ts = o.get("timestamp", "")
            if out_of(ts) or o.get("isSidechain"):
                continue
            m = o.get("message") or {}
            c = m.get("content")
            blocks = c if isinstance(c, list) else []
            row = lambda k, a, b="": cp or print("\t".join([sid, ts[:16], k, clip(a), clip(b), test]))
            at = o.get("attachment")
            if isinstance(at, dict) and at.get("hookEvent") == "PreToolUse" and at.get("toolUseID") in uses and "updatedInput" in str(at.get("stdout")):
                try:
                    new = json.loads(at["stdout"])["hookSpecificOutput"]["updatedInput"]
                except (ValueError, KeyError, TypeError):
                    new = None
                if new is not None and new != uses[at["toolUseID"]][1]:   # the transcript keeps the input Claude wrote
                    rewrote.setdefault(at["toolUseID"], set()).add(clip(at.get("command") or at.get("hookName") or "?", 120))
            if o.get("type") == "assistant":
                for b in blocks:
                    if b.get("type") == "tool_use":
                        uses[b.get("id")] = (b.get("name"), b.get("input") or {})
                        rsp[b.get("id")] = m.get("id") or o.get("requestId")
                        if b.get("name") == "AskUserQuestion":
                            qs = (b.get("input") or {}).get("questions") or [{}]
                            row("ask", qs[0].get("question", ""))
                    if b.get("type") == "text":
                        t = b.get("text", "")
                        for cmd in re.findall(r"`! ([^`]+)`", t):
                            row("bang", cmd)
                        mm = SELF.search(t)
                        if mm:
                            row("self", t[max(0, mm.start() - 80): mm.start() + 160])
            if o.get("type") == "user":
                pd = o.get("permissionDecision") or {}
                for b in blocks:
                    if b.get("type") != "tool_result":
                        continue
                    name, inp = uses.get(b.get("tool_use_id"), ("?", {}))
                    arg = inp.get("command") or inp.get("file_path") or inp.get("to") or json.dumps(inp)[:200]
                    rc = b.get("content")
                    rc = rc if isinstance(rc, str) else " ".join(x.get("text", "") for x in rc or [] if isinstance(x, dict))
                    if pd.get("decision") == "reject":
                        # The hook's or classifier's own words, so a split hint can be told from a refusal.
                        msg = " ".join(rc.split())[:160]
                        row("deny", f"{name}: {arg}", f"{pd.get('source')}/{pd.get('reasonType')}: {msg}")
                        if "gave no verdict" in rc and not test and not cp:
                            full = " ".join(rc.split())
                            cause = next((k for k, t in NOVERDICT if t in full), "other")
                            nv[cause] += 1
                            if cause in ("hook_changed", "sibling_changed"):
                                unsure.append((b.get("tool_use_id"), cause))
                    elif b.get("is_error"):
                        row("err", f"{name}: {arg}", rc.strip().split("\n")[0])
                    if name == "Bash":
                        row("bash", inp.get("command", ""), pd.get("reasonType") or pd.get("source") or "")
                txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in blocks if b.get("type") == "text")
                k = said(o, txt)
                if k == "xmsg":
                    mm = re.search(r"<cross-session-message[^>]*>", txt)
                    row("xmsg", mm.group(0) if mm else "", txt[mm.end():][:200] if mm else "")
                elif k == "ran":
                    for cmd in RAN.findall(txt):
                        row("ran", cmd.strip())
                elif k == "human":
                    row("human", txt)
        done |= mine
        for tid, cause in unsure:
            ids = [tid] if cause == "hook_changed" else [t for t in rsp if t != tid and rsp[t] and rsp[t] == rsp.get(tid)]
            by_hook[" + ".join(sorted(set().union(*(rewrote.get(t, ()) for t in ids))))][cause] += 1
    print("noverdict " + " ".join(f"{k}={v}" for k, v in nv.items()), file=sys.stderr)
    for h, c in sorted(by_hook.items(), key=lambda x: -sum(x[1].values())):
        print(f"noverdict_hook hook_changed={c['hook_changed']} sibling_changed={c['sibling_changed']} "
              + (h or "can't tell: the transcript shows no hook's rewrite"), file=sys.stderr)


RAN = re.compile(r"<bash-input>([\s\S]*?)</bash-input>")


def said(o, txt):
    """What a user line's text is: xmsg (another session), ran (the user's `!` commands), human, or ''."""
    if "cross-session-message" in txt:
        return "xmsg"
    if "<bash-input>" in txt:
        return "ran"
    return "human" if txt and not o.get("toolUseResult") and not txt.startswith("<") and not o.get("isMeta") \
        and not o.get("isCompactSummary") else ""


CMD_ROW = re.compile(r"<(command-(name|message)|local-command-[a-z]+|bash-(input|stdout|stderr))>")


def first_of(first, txt):
    """The first prompt once TXT arrives (lib.sh first_prompt): a slash or `!` command row holds only until another
    prompt follows (a `/model` before the brief), except a /retro or /rnd one, which kind_of reads."""
    if txt.startswith("This session is being continued"):
        return first
    if not first or CMD_ROW.match(first) and not CMD_ROW.match(txt) \
            and not re.search(r"<command-name>/?(session-orchestration:)?(rnd|retro)<", first):
        return txt
    return first


def headless(f):
    """A test session: a `-p` run (entrypoint sdk-cli) or one in dontAsk mode (permission tests); '' otherwise."""
    s = open(f, errors="replace").read()
    return "-p" if '"entrypoint":"sdk-cli"' in s else "dontAsk" if '"permissionMode":"dontAsk"' in s else ""


def requests(f, whole=False):
    """Main-loop requests inside the window (all of them if WHOLE), each once: (ts, context tokens, USD)."""
    seen = set()
    for _, o in lines(f):
        ts = o.get("timestamp") or ""
        rid = o.get("requestId")
        if (out_of(ts) and not whole) or o.get("type") != "assistant" or o.get("isSidechain") or not rid or rid in seen:
            continue
        seen.add(rid)
        m = o.get("message") or {}
        u = m.get("usage") or {}
        yield ts, ctx_of(u), \
            req_usd(u, m.get("model"))


def context(days=7, split="", project=""):
    """Context per request: a row per scope (all, since SPLIT, projects matching PROJECT): requests, average, median,
    over 200K and their excess, base (a session's first request, for sessions that started in the window) median.
    Then `over` rows (sessions with requests over 200K), `fork` rows (session pairs sharing >= 10 messages), `tools`
    rows (main threads' tool results by tool: count, bytes) and `tool` rows (each session's 5 biggest tool results:
    tool, bytes, the command's, path's or input's opening; sessions by their tool results' bytes)."""
    window(days)
    reqs, first, ids, results, done = [], {}, {}, {}, set()
    for f in transcripts():
        sid, proj = os.path.basename(f)[:8], os.path.basename(os.path.dirname(f))
        ids[sid] = {o["uuid"] for _, o in lines(f) if o.get("uuid") and o.get("type") in ("user", "assistant")}
        results[sid] = tool_results(f, done)
        mine = [(sid, proj, ts, c) for ts, c, _ in requests(f)]
        reqs += mine
        # Base: the transcript's very first request, if that falls in the window (a session started before it doesn't count).
        start = next(requests(f, whole=True), None)
        if start and not out_of(start[0]):
            first[sid] = (sid, proj, start[0], start[1])
    print("scope\treqs\tavg\tmedian\tover200K\texcess\tbase_median\tbase_n")
    med = lambda xs: sorted(xs)[len(xs) // 2] if xs else 0
    scopes = [("all", lambda r: True)] + ([(f"since {split}", lambda r: r[2] >= split)] if split else []) \
        + ([(f"project {project}", lambda r: re.search(project, r[1]))] if project else [])
    for label, keep in scopes:
        rs, base = [r[3] for r in reqs if keep(r)], [v[3] for v in first.values() if keep(v)]
        big = [c for c in rs if c > 200_000]
        print("\t".join(map(str, [label, len(rs), round(sum(rs) / max(len(rs), 1)), med(rs), len(big),
                                  sum(c - 200_000 for c in big), med(base), len(base)])))
    over = {}
    for s, p, _, c in reqs:
        if c > 200_000:
            a = over.setdefault(s, [0, 0, 0, p])
            a[0] += 1; a[1] += c - 200_000; a[2] = max(a[2], c)
    for s, (n, e, pk, p) in sorted(over.items(), key=lambda kv: -kv[1][1]):
        print(f"over\t{s}\t{n}\t{e}\t{pk}\t{p[-45:]}")
    sids = sorted(ids)
    for i, a in enumerate(sids):
        for b in sids[i + 1:]:
            n = len(ids[a] & ids[b])
            if n >= 10:
                print(f"fork\t{a}\t{b}\t{n}")
    by = collections.defaultdict(lambda: [0, 0])
    for rs in results.values():
        for nm, n, _ in rs:
            by[nm][0] += 1; by[nm][1] += n
    for nm, (k, n) in sorted(by.items(), key=lambda kv: -kv[1][1]):
        print(f"tools\t{nm}\t{k}\t{n}")
    for sid, rs in sorted(results.items(), key=lambda kv: -sum(r[1] for r in kv[1])):
        for nm, n, what in sorted(rs, key=lambda r: -r[1])[:5]:
            print(f"tool\t{sid}\t{nm}\t{n}\t{what}")


def image_bytes(src, dims):
    """An image block's size as text bytes: its tokens (width x height / 750 of the size shown, at most 4784) at 2.6
    bytes a token, reads()'s prose ratio. The size: DIMS (toolUseResult.file.dimensions), else a PNG's own header,
    else 1600 tokens."""
    w, h = (dims.get("displayWidth") or dims.get("originalWidth"), dims.get("displayHeight") or dims.get("originalHeight")) \
        if isinstance(dims, dict) else (None, None)
    if not (w and h):
        try:
            head = base64.b64decode(str(src.get("data") or "")[:32])
        except ValueError:
            head = b""
        if head[:4] == b"\x89PNG" and len(head) == 24:
            w, h = int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")
    return round((min(w * h / 750, 4784) if w and h else 1600) * 2.6)


# A path's folders inside a command (not a URL's): dropped, so its opening reaches the file's name
DIRS = re.compile(r"(?<![\w.:/])~?/(?:[^\s\"'/;|&]+/)+(?=[^\s\"'/;|&])")


def opening_of(inp):
    """What a tool call was about, in 60 characters: its command (paths cut to their file), its file's path (the end of
    it), URL, pattern, description or whole input."""
    key = next((k for k in ("command", "file_path", "notebook_path", "url", "pattern", "description") if inp.get(k)), None)
    arg = str(inp[key]) if key else json.dumps(inp)
    if key in ("file_path", "notebook_path"):
        arg = doc_key(arg)
        return clip(arg if len(arg) <= 60 else "…" + arg[-59:], 60)
    return clip(DIRS.sub("", arg) if key == "command" else arg, 60)


def tool_results(f, done):
    """Main transcript F's tool results in the window as (tool, bytes, opening): bytes of the result's text (an image:
    image_bytes()), opening the call's opening_of(). A fork's copy of its parent's results is left out (copied(), DONE)."""
    calls, out, mine = {}, [], set()
    for _, o in lines(f):
        m = o.get("message")
        if copied(o, done, mine) or o.get("isSidechain") or not isinstance(m, dict) or not isinstance(m.get("content"), list):
            continue
        for b in m["content"]:
            if not isinstance(b, dict):
                continue
            if b.get("type") == "tool_use":
                inp = b.get("input") if isinstance(b.get("input"), dict) else {}
                calls[b.get("id")] = (b.get("name") or "?", opening_of(inp))
            elif b.get("type") == "tool_result" and not out_of(o.get("timestamp") or ""):
                rc, tr = b.get("content"), o.get("toolUseResult")
                fl = tr.get("file") if isinstance(tr, dict) else None
                dims = fl.get("dimensions") if isinstance(fl, dict) else None
                n = len(rc.encode()) if isinstance(rc, str) else sum(
                    image_bytes(x.get("source") or {}, dims) if x.get("type") == "image" else
                    len(str(x.get("text") or (x.get("source") or {}).get("data") or "").encode()) for x in rc or [] if isinstance(x, dict))
                nm, what = calls.get(b.get("tool_use_id"), ("?", ""))
                out.append((nm, n, what))
    done |= mine
    return out


# The CLI (`…-cli[@version]`, `gh` or `glab`) where a command starts (after npx, env, rtk proxy or VAR=x), so a
# grep, a message or a heredoc body that only mentions one doesn't count (unit_hits drops bodies no shell runs).
# The PR number may follow a `-R OWNER/REPO`; a merge may name the PR by its URL (unit_hits keys it OWNER/REPO#N).
# Posts: Bitbucket's and Forgejo's `pr comment create`, gh's `pr comment` or `pr review`, glab's `mr note`.
CLI = (r"(?:^|[;&|(\n])\s*(?:[A-Za-z_]\w*=\S*\s+|(?:env|command|sudo|rtk proxy|npx(?:\s+-y)?)\s+)*"
       r"(?:\S*-cli(?:@\S+)?|(?:\S*/)?gh|(?:\S*/)?glab)\s+")
REPO = r"(?:(?:-R|--repo)[ =]\S+\s+)?"
# A GitHub merge through the plugin: swarm land OWNER/REPO#N. (Its BRANCH form names the target branch,
# the same for every landing, so it can't key a unit.)
LANDS = (r"(?:^|[;&|(\n])\s*(?:[A-Za-z_]\w*=\S*\s+|(?:env|command|bash|rtk proxy)\s+)*(?:\S*session-status\s+--|(?:\S*/)?swarm\s+)land\s+"
         r"[\"']?([\w.-]+/[\w.-]+#\d+)")
UNITS = {"merge": r"(?:" + CLI + r"(?:pr|mr) merge\s+" + REPO + r"((?:https?://\S+/)?\d+)|" + LANDS + ")",
         "done": CLI + r"issue transition (\S+) --to \"?Ready for Test",
         "post": CLI + r"(?:pr comment create|pr comment|pr review|mr note)\s+" + REPO + r"(\d+)"}
# Where a project has neither tracker nor code host, a task's commit stands in for its merge (stands_in()).
WORD = r"""(?:"[^"]*"|'[^']*'|[^\s"'])+"""   # a shell word, quoted parts and all
COMMIT = (r"(?:^|[;&|(\n])\s*(?:[A-Za-z_]\w*=\S*\s+|(?:env|command|rtk proxy|rtk|then|do|else)\s+)*(?:[^\s\"']*/)?git\s+"
          r"(?:(?:-[Cc]\s+" + WORD + r"|--[a-z]" + WORD + r")\s+)*(commit)(?![\w-])"
          r"(?![^;&|\n\"']*\s--dry-run\b)")


def stands_in(o_):
    """Whether units counts commits when it finds no merge or finished ticket: a ROOT whose config says neither tracker
    nor host, and no regex or list passed (O_). ROOT may also be the cwd, when --project is its transcript folder's name
    (a retro-brief.md has it so). The remote is asked too: setup writes host none for a GitLab one, which only warns."""
    import shlex, subprocess
    cwd = os.getcwd()
    root = ROOT or (cwd if PROJECT_ARG == re.sub(r"[^A-Za-z0-9]", "-", cwd) else None)
    if not root or {"--merge", "--done", "--merged", "--prs"} & set(o_):
        return False
    try:
        return all(lib(f"cd {shlex.quote(root)} && {c} 2>&1") == "none" for c in ("config tracker", "config host", "detect_host"))
    except (OSError, subprocess.SubprocessError) as e:
        print(f"note: no stand-in, the project's tracker and host couldn't be read ({type(e).__name__})", file=sys.stderr)
        return False


def units(days=7, *opts):
    """Units of work whose command ran (its result is neither an error nor a denial): `merge`, `done` (a ticket
    finished) and `post` (a review comment posted from a review session: its start line's kind is review, or with no start line its name or first prompt says
    review; a --parent-id reply left out; a PR review session that posted nothing counts its done reply instead), one
    row per unit id, first time. A merge no session ran is a row too: session `gemini` (a Gemini run's report says merged)
    or `host` (--merged FILE, an adapter's `yesterday` output; --prs PRS_JSON [--repo OWNER/REPO], a PR merged from a
    branch named after a session or its task; `gemini` when that is a Gemini run's). --merge/--done/--post RX override the regexes (one capture group: the id);
    --project (a global option) keeps one project's transcripts. The totals line on stderr gives USD per
    merge no Gemini run made (per_claude_merge) and per finished ticket over those sessions, and per post over the
    review sessions among them."""
    window(days)
    o_ = dict(zip(opts[::2], opts[1::2]))
    rx = {k: re.compile(o_.get(f"--{k}", v)) for k, v in UNITS.items()}
    if stands_in(o_):
        rx["stand-in"] = re.compile(COMMIT)
    found, total, review, keys, names, commits = {}, 0.0, 0.0, set(), set(), {}   # commits: task -> its stand-in row
    starts = {}   # sess hash: [(t, kind)] in time order (a reused name has several)
    for o in log_lines("start"):
        if o.get("sess"):
            starts.setdefault(o["sess"], []).append((o["t"], o.get("what")))
    print("kind\tid\tsession\tts\tcommand")
    for f in transcripts():
        sid = os.path.basename(f)[:8]
        cost = sum(c for _, _, c in requests(f))
        total += cost
        hits, is_review, first, called = unit_hits(f, rx, starts)
        names |= called
        if k := task().search(first):
            keys.add(k.group(1))
        for key, ts, cmd in hits:
            if key[0] == "stand-in":
                if not any(COORD_NAME.search(x) for x in called):
                    uid = k.group(1) if k else re.sub(r"-prev-\d+$", "", sorted(called)[0]) if called else sid
                    commits.setdefault(uid, [sid, ts[:16], clip(cmd, 120)])
            elif key not in found:
                found[key] = sid
                print("\t".join([key[0], key[1], sid, ts[:16], clip(cmd, 120)]))
        if is_review:
            review += cost
    ran = sum(1 for key in found if key[0] == "merge")
    if o_.get("--keys"):
        with open(o_["--keys"], "w", encoding="utf-8") as fh:
            fh.write(" ".join(sorted(keys)) + "\n")
    ours = [key[1] for key in found if key[0] == "merge"]

    def add(ref, sid, ts, text):   # a merge no session's command ran, unless its PR is counted already
        if not any(same_pr(ref, o) for o in ours):
            ours.append(ref)
            found[("merge", ref)] = sid
            print("\t".join(["merge", ref, sid, ts, text]))
    agy = [r for r in agy_runs() if not PROJECT_ROOT or PROJECT_ROOT(r["root"])]
    # a run's branch and task are its name; one a Claude session took over under that name is Claude's
    gem_names = {r["name"] for r in agy} - {re.sub(r"-prev-\d+$", "", n) for n in names}
    who = lambda name: "gemini" if name in gem_names else "host"
    for r in agy:
        if r["merged"] and r["end_at"] and r["end_at"] >= CUT:
            add(r["merged"], "gemini", time.strftime("%Y-%m-%dT%H:%M", time.gmtime(r["end_at"])), f"{r['name']}: merged by a Gemini run")
    if o_.get("--merged"):
        for key, ts, ref in host_merges(o_["--merged"], keys):
            add(ref, who(key), ts, f"{key}: merged on the code host")
    if o_.get("--prs"):
        base, starts_ = {re.sub(r"-prev-\d+$", "", n) for n in names} | keys, tuple(k + "-" for k in keys)
        with open(o_["--prs"], encoding="utf-8") as fh:
            prs = json.load(fh)
        for p in sorted(prs, key=lambda p: p.get("mergedAt") or ""):
            br, at = (p.get("headRefName") or "").rsplit("/", 1)[-1], (p.get("mergedAt") or "")[:19]
            if at and not out_of(at) and not p.get("isCrossRepository") and (br in base or br in gem_names or br.startswith(starts_)):
                add(f"{o_['--repo']}#{p['number']}" if o_.get("--repo") else str(p["number"]), who(br), at[:16],
                    f"{br}: merged on the code host")
    n = {k: sum(1 for key in found if key[0] == k) for k in UNITS}
    by = {w: sum(v == w for v in found.values()) for w in ("gemini", "host")}

    def per(k, v):   # a Gemini run's merge costs no USD, so it never divides them
        d = v - by["gemini"] if k == "merge" else v
        cost = f" per_{'claude_merge' if k == 'merge' else k}={(review if k == 'post' else total) / d:.1f}" if d else ""
        return f"{k}={v}{cost}"
    print(f"usd={total:.0f} review_usd={review:.1f} " + " ".join(per(k, v) for k, v in n.items())
          + "".join(f" merge_{w}={v}" for w, v in by.items()) + f" merge_ran={ran} rates={RATES_ID}",
          file=sys.stderr)
    if "stand-in" in rx and not n["merge"] and not n["done"]:
        for uid, r in commits.items():
            print("\t".join(["stand-in", uid, *r]))
        print(f"stand-in (no tracker, no code host: a task with a commit counts as one finished unit): tasks={len(commits)}"
              + (f" per_task={total / len(commits):.1f}" if commits else ""), file=sys.stderr)


def same_pr(a, b):
    """Whether two PR refs are one: the same number, and the same repo when both name one (`merge 22` names none)."""
    (ra, _, na), (rb, _, nb) = a.rpartition("#"), b.rpartition("#")
    ra, rb = ra.split("/")[-1], rb.split("/")[-1]
    return na == nb and (not ra or not rb or ra == rb)


def host_merges(path, keys):
    """PRs merged in the window, whoever pressed merge, from an adapter's `yesterday EPOCH KEY…` output (rows
    `KEY<TAB>…`, events `  EPOCH<TAB>REPO#N merged[ by NAME]`): [(key, ts, REPO#N)] for the keys sessions worked on."""
    out, key = [], None
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if not line.strip():
                continue
            if not line[0].isspace():
                key = line.split("\t")[0].strip()
                continue
            ep, _, text = line.strip().partition("\t")
            m = re.match(r"(\S+#\d+) merged\b", text)
            if m and key in keys and ep.isdigit() and CUT <= int(ep) <= END:
                out.append((key, time.strftime("%Y-%m-%dT%H:%M", time.gmtime(int(ep))), m.group(1)))
    return out


def unit_hits(f, rx, starts=None):
    """A transcript's units whose command ran: ([(key, ts, command)], whether it's a review session, its first
    prompt, every name it had). key is
    (kind, id), or (kind, id, session) for a post. A review session: the kind of the start line (STARTS: sess hash to
    [(t, kind)]) one of its names hashes to, the latest before it began as kinds() joins them, else (no start line)
    its name or first prompt says review."""
    sid, uses, name, first, hits, names, ts0 = os.path.basename(f)[:8], {}, "", "", [], set(), ""
    dones, replied = {}, ""   # the reply tool's done calls (id: ts), and when the first went through
    for _, o in lines(f):
        ts = o.get("timestamp") or ""
        ts0 = ts0 or ts
        name = o.get("agentName") or name
        names.update(n for n in (o.get("agentName"), o.get("customTitle")) if n)
        c = (o.get("message") or {}).get("content")
        if not first and o.get("type") == "user" and isinstance(c, str) and not c.startswith("<"):
            first = c[:200]
        # Only the conversation's own rows: an api-request-blob repeats a call with no timestamp.
        if out_of(ts) or o.get("isSidechain") or o.get("type") not in ("user", "assistant"):
            continue
        for b in c if isinstance(c, list) else []:
            if b.get("type") == "tool_use" and b.get("name") == "Bash":
                uses[b.get("id")] = (ts, (b.get("input") or {}).get("command", ""))
            if b.get("type") == "tool_use" and str(b.get("name")).endswith("__reply") and (b.get("input") or {}).get("done"):
                dones[b.get("id")] = ts
            if b.get("type") == "tool_result" and b.get("tool_use_id") in dones and not b.get("is_error"):
                replied = replied or dones[b["tool_use_id"]]
            if b.get("type") != "tool_result" or b.get("tool_use_id") not in uses:
                continue
            ts, cmd = uses.pop(b["tool_use_id"])  # a result line may carry no timestamp: the call's
            if b.get("is_error") or (o.get("permissionDecision") or {}).get("decision") == "reject" or "--help" in cmd:
                continue
            cmd = heredoc_text_dropped(cmd)
            repo = re.search(r"(?:--repo|-R)[ =](\S+)", cmd)
            for k, r in rx.items():
                for mt in r.finditer(cmd):
                    # a --parent-id reply answers a thread (often a reviewer on one's own PR): not a review posted
                    if k == "post" and re.match(r"[^;&|\n]*\s--parent-id\b", cmd[mt.end():]):
                        continue
                    uid = next(g for g in mt.groups() if g)   # merge: a CLI's number or URL, or --land's ref
                    uid = re.sub(r"^https?://[^/]+/([^/]+/[^/]+)/(?:pull|-/merge_requests)/(\d+)$", r"\1#\2", uid)
                    uid = f"{repo.group(1)}#{uid}" if repo and k != "done" and "#" not in uid else uid  # PR numbers repeat across repos
                    hits.append(((k, uid, sid) if k == "post" else (k, uid), ts, cmd))  # a later review round is another post
    t0 = P(ts0).timestamp() if ts0 else float("inf")
    ks = [next((k for t, k in reversed(starts[h]) if t - 60 <= t0), None) for h in
          (hashlib.sha256(n.encode()).hexdigest()[:12] for n in names) if h in (starts or {})]
    ks = [k for k in ks if k]
    review = "review" in ks if ks else bool(re.search("review", name + first, re.I))
    # A PR review that replies done instead of posting is a review unit too: its PR from the brief's `Review
    # OWNER/REPO#N` line (review-watch.md), else its name review-REPO-N[-rK].
    # shortcut: per transcript, so a handed-over round whose predecessor posted and successor replied done counts
    # twice; join the Supersedes: chain if handovers mid-review show up in units.
    pr = next((f"{m.group(1)}#{m.group(2)}" for m in [re.search(r"^Review ([\w.-]+/[\w.-]+)#(\d+)\b", first, re.M)] if m), None) or \
        next((f"{m.group(1)}#{m.group(2)}" for n in sorted(names) if (m := REVIEW_NAME.search(n))), None)
    if review and replied and pr and not any(x[0][0] == "post" for x in hits):
        hits.append((("post", pr, sid), replied, "reply done (review replied, not posted)"))
    return [x for x in hits if review or x[0][0] != "post"], review, first, names


# A PR review session's name (review-watch.md: [PREFIX-]review-REPO-N, a re-review round K's -rK; a handed-over
# one's -prev-J, which alone isn't a PR: docs-review-prev-1)
REVIEW_NAME = re.compile(r"review-(?!prev-\d+$)([\w.-]+?)-(\d+)(?:-r(\d+))?(?:-prev-\d+)?$")


# The approved-action hook's heredoc rule (hooks/approved-action.sh, lex, safe with CAT), so units counts what the
# hook gates: heredoc bodies are dropped only when nothing but cat runs in the command without them.
PRE = set("env command time nohup rtk proxy then do else ! { } if elif while until done fi esac".split())


def lex(s, q=""):
    """S with quoting resolved, as the hook's lex: (text, quote still open). A # at a word start is a command `#`."""
    o, j = [], 0
    while j < len(s):
        c = s[j]
        if c == "\\" and q in ("", '"'):
            o.append("_"); j += 2; continue
        if not q and c == "#" and (j == 0 or s[j - 1] in " \t\n;|&()"):
            o.append(";#"); j += 1; continue
        if not q:
            if c in "\"'":
                q = c
            else:
                o.append(c)
        elif c == q:
            q = ""
        elif q == '"' and (c == "`" or s[j:j + 2] == "$("):
            o.append(c)
        else:
            o.append("_" if c in ";|&()<>`$\n" else c)
        j += 1
    return "".join(o), q


def only_cat(u):
    """Every command in lexed text U is cat, and nothing sets a variable (the hook's safe(U, 1))."""
    for seg in re.split(r"[;|&()`\n]|\$\(", u):
        t = ""
        for x in seg.split():
            if x in PRE:
                continue
            if re.match(r"[A-Za-z_]\w*=", x):
                return False
            t = x; break
        if t and t != "cat":
            return False
    return True


def heredoc_text_dropped(cmd):
    """CMD without its heredoc bodies when only cat runs in the rest (cat > f <<EOF … EOF), else CMD."""
    out, body, rows, i, q, cut = [], [], cmd.split("\n"), 0, "", False
    while i < len(rows):
        line = rows[i]
        u, q = lex(line, q)
        out.append(line); body.append(False)
        i += 1
        m = re.search(r"<<(-?)\s*([A-Za-z_]\w*)", u)
        if q or re.search(r"\(\(|<<<", u) or line.endswith("\\") or not m or u.count("<<") > 1:
            continue
        end = next((k for k in range(i, len(rows)) if (rows[k].lstrip("\t") if m.group(1) else rows[k]) == m.group(2)), None)
        if end is None:
            continue
        out.extend(rows[i:end + 1]); body.extend([True] * (end + 1 - i)); i = end + 1; cut = True
    kept = [x for x, b in zip(out, body) if not b]
    return "\n".join(kept if cut and only_cat(lex("\n".join(kept))[0]) else out)


# A successor's first prompt: --handover's `Supersedes: ID`, a brief's `You replace session ID`, or a coordinator's
# `You succeed "NAME" (ID8)` starting a line (swarm coord successor: the CLI's prompt and Desktop's start_session
# one alike; an older one after `Act as a coordinator. `), not a brief that only quotes the form.
SUP = re.compile(r'(?:Supersedes: |[Yy]ou replace (?:session )?|^(?:Act as a coordinator\. )?You succeed "[A-Za-z0-9._-]+" \()([0-9a-f]{8})')


def stat(f):
    """One session's numbers inside the window, for chunks and trial. growth: the sum of context increases between
    requests (each message id once), not counting a session's first request or the one after a compaction. adv, adv_usd:
    its advisor calls and their cost, its subagents' included (usd has only its own thread's, as for every request).
    For marks: ctxs (each request's context above 0), mids (requests per model id, as handoff.models keys it), soft
    and hard (the context watch said so), edit (the index in ctxs of the request after the first edit), cut (the index
    in ctxs of the first request after the first compaction), self_handover."""
    s = dict(sid=os.path.basename(f)[:8], first="", ts0="", ts1="", growth=0, peak=0, inp=0, out=0, cr=0, cw=0,
             turns=0, comp=0, models={}, findings=0, reviews=0, steps=0, done_t=set(), usd=0.0, names=set(), nudges=0,
             done_at="", adv=0, adv_usd=0.0, ctxs=[], mids={}, soft=False, hard=False, edit=None, cut=None,
             self_handover=False, entry="", effort="")
    seen, prev, done_ids, reply_ids = set(), None, set(), set()
    for _, o in lines(f):
        ts, t = o.get("timestamp") or "", o.get("type")
        s["entry"] = s["entry"] or o.get("entrypoint") or ""
        m = o.get("message") or {}
        c = m.get("content")
        blocks = c if isinstance(c, list) else []
        txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in blocks if b.get("type") == "text")
        if t == "user" and not s["first"] and not o.get("isSidechain") and said(o, txt) == "human":
            s["first"], s["ts0"] = txt, ts  # the brief, even before the window (it holds the markers); not a step-in
            continue
        if out_of(ts) or o.get("isSidechain"):
            continue
        if t in ("agent-name", "custom-title"):   # every name it had: a handed-over session is renamed NAME-prev-K
            s["names"].add(o.get("agentName") or o.get("customTitle") or "")
        if t == "system" and o.get("subtype") == "compact_boundary":
            s["comp"] += 1
            prev = None
            s["cut"] = len(s["ctxs"]) if s["cut"] is None else s["cut"]
        if t == "attachment" and (o.get("attachment") or {}).get("type") == "hook_additional_context":
            hook = str(o["attachment"].get("content"))   # the context watch's own words, not a tool result quoting them
            s["soft"] = s["soft"] or bool(re.search(r"Context is at \d+K: ", hook))
            s["hard"] = s["hard"] or bool(re.search(r"Context is at \d+K, past the hard stop", hook))
        if t == "assistant":
            s["effort"] = s["effort"] or str(o.get("effort") or "")
            # The coordinator app's sessions have no reply tool: a turn whose first or last line is `done` or `done: …`
            # (the two lines the app reads) is theirs
            ends = txt.strip().splitlines()
            if s["entry"] == "sdk-ts" and m.get("stop_reason") == "end_turn" and any(re.match(r"done(?::|\s*$)", x) for x in ends[:1] + ends[-1:]):
                s["done_at"] = s["done_at"] or ts
            rid = m.get("id") or o.get("requestId")
            if rid and rid not in seen:
                seen.add(rid)
                u = m.get("usage") or {}
                ctx = ctx_of(u)
                s["growth"] += max(0, ctx - prev) if prev is not None else 0
                prev = ctx
                s["peak"] = max(s["peak"], ctx)
                s["inp"] += u.get("input_tokens", 0); s["out"] += u.get("output_tokens", 0)
                s["cr"] += u.get("cache_read_input_tokens", 0); s["cw"] += u.get("cache_creation_input_tokens", 0)
                s["turns"] += 1
                n, c = advisor(u); s["adv"] += n; s["adv_usd"] += c
                s["usd"] += usd(*req_tokens(u), m.get("model")) + c   # req_usd, its advisor scanned once
                s["ts1"] = max(s["ts1"], ts)
                mod = re.search(r"opus|sonnet|haiku|fable|mythos", str(m.get("model")))
                if mod:
                    s["models"][mod.group(0)] = s["models"].get(mod.group(0), 0) + 1
                if ctx > 0:
                    s["ctxs"].append(ctx)
                mid = re.sub(r"(-\d{8})?(\[1m\])?$", "", str(m.get("model") or ""))   # context-watch.sh thresholds()' key
                if mid and mid != "<synthetic>":
                    s["mids"][mid] = s["mids"].get(mid, 0) + 1
            for b in blocks:
                cmd = str((b.get("input") or {}).get("command", "")) if b.get("type") == "tool_use" and b.get("name") == "Bash" else ""
                if b.get("type") == "tool_use" and b.get("name") in EDITS and s["edit"] is None:
                    s["edit"] = len(s["ctxs"])
                h = HANDOVER.search(cmd)
                s["self_handover"] = s["self_handover"] or bool(h and h.group(1) == "handover" and re.search(r"--self\b", cmd))
                if PLAN_DONE.search(cmd):
                    done_ids.add(b.get("id"))
                if b.get("type") == "tool_use" and b.get("name") == "ReportFindings":
                    s["findings"] += len((b.get("input") or {}).get("findings") or [])
                if b.get("type") == "tool_use" and b.get("name") == "Skill" and \
                        str((b.get("input") or {}).get("skill", "")).split(":")[-1] == "code-review":
                    s["reviews"] += 1
                if b.get("type") == "tool_use" and re.search(r"(?:^|__)reply$", str(b.get("name"))) and \
                        (b.get("input") or {}).get("done"):
                    reply_ids.add(b.get("id"))
        if t == "user":
            for b in blocks:   # the chunk line this session's own `swarm plan done` printed: its t joins it to the log
                if not isinstance(b, dict) or b.get("type") != "tool_result":
                    continue
                r = b.get("content")
                r = r if isinstance(r, str) else " ".join(x.get("text", "") for x in r or [] if isinstance(x, dict))
                if b.get("tool_use_id") in done_ids:
                    s["done_t"].update(int(x) for x in re.findall(r'\{"t":(\d+),"k":"chunk"', r))
                # a `reply … done` the done gate let through (a refused one comes back as an error)
                if b.get("tool_use_id") in reply_ids and not b.get("is_error"):
                    s["done_at"] = s["done_at"] or ts
            s["reviews"] += len(re.findall(r"<command-name>/?(?:[\w-]+:)?code-review</command-name>", txt))
            k = said(o, txt)
            if k == "ran":
                s["steps"] += len(RAN.findall(txt))
            elif k == "human":
                s["steps"] += 1
            elif k == "xmsg":
                s["nudges"] += 1
    if not seen:
        return None
    # /code-review runs in a subagent (the session's subagents/ transcripts): it reports through ReportFindings, or as
    # a ```json list of findings (each with a failure_scenario) in its last message.
    # Each subagent consults the advisor on its own: its calls count too (each message id once).
    for sub in glob.glob(f"{f[:-6]}/subagents/*.jsonl"):
        last, sub_seen = "", set()
        for _, o in lines(sub):
            if o.get("type") == "assistant" and not out_of(o.get("timestamp") or ""):
                m = o.get("message") or {}
                rid = m.get("id") or o.get("requestId")
                if rid and rid not in sub_seen:
                    sub_seen.add(rid)
                    n, c = advisor(m.get("usage") or {}); s["adv"] += n; s["adv_usd"] += c
                for b in (o.get("message") or {}).get("content") or []:
                    if isinstance(b, dict) and b.get("type") == "tool_use" and b.get("name") == "ReportFindings":
                        s["findings"] += len((b.get("input") or {}).get("findings") or [])
                    if isinstance(b, dict) and b.get("type") == "text":
                        last = b.get("text", "")
        for block in re.findall(r"```json\s*(\[[\s\S]*?\])\s*```", last):
            try:
                s["findings"] += sum(1 for x in json.loads(block) if isinstance(x, dict) and "failure_scenario" in x)
            except ValueError:
                pass
    mark = lambda rx: (re.search(rx, s["first"], re.M) or [None, ""])[1]
    s.update(task=brief_key(s["first"]), chunk=mark(r"^Chunk: (\S+)"), sup=mark(SUP.pattern),
             model=max(s["models"], key=s["models"].get, default="?"))
    s["ts0"] = s["ts0"] or s["ts1"]
    # A split retro's section session replies nothing by design (SKILL.md, Split run): its done is DIR/sections/G.status
    # saying done, at its last request.
    sec = re.search(r"^Session task: retro run, scope \w+, section group ([^,]+), run (\S+?)\.(?:\s|$)", s["first"], re.M)
    if sec and not s["done_at"]:
        st = os.path.join(sec.group(2), "sections", sec.group(1) + ".status")
        if os.path.isfile(st):
            with open(st, encoding="utf-8", errors="replace") as fh:
                s["done_at"] = s["ts1"] if fh.read().startswith("done") else s["done_at"]
    return s


def stats(every=False):
    """Every session's stat in the window, by 8-char id, with `task` and `chunk` carried to successors (Supersedes:)
    and `handoff` set on a predecessor: after (it was compacted first) or before. EVERY: past --project too."""
    ss = {}
    for f in transcripts(every):
        s = stat(f)
        if s:
            ss[s["sid"]] = s
    for s in sorted(ss.values(), key=lambda s: s["ts0"]):  # a predecessor starts first, so it's resolved first
        p = ss.get(s["sup"])
        if p:
            s["task"], s["chunk"] = s["task"] or p["task"], s["chunk"] or p["chunk"]
            p["handoff"] = "after" if p["comp"] else "before"
    return ss


def log_lines(k):
    """The usage log's lines of kind K (lib.sh usage), up to the window's end: chunk {t, what, model, effort, est, act},
    start {t, what, model, effort, sess, size, advisor}, escalate {t, what, model, effort, sess}."""
    log = os.path.join(STATE, "usage.jsonl")
    if not os.path.exists(log):
        return []
    return sorted((o for _, o in lines(log) if isinstance(o, dict) and o.get("k") == k
                   and isinstance(o.get("t"), (int, float)) and o["t"] <= END), key=lambda o: o["t"])


def log_gap():
    """Why the usage log can't measure the window, or None: it's missing, empty, or starts after the window's end (an
    old window rerun with --until). A log with lines by then measures, zeros included."""
    log = os.path.join(STATE, "usage.jsonl")
    if not os.path.exists(log):
        return "no usage log (telemetry off, or nothing logged yet)"
    ts = [o["t"] for _, o in lines(log) if isinstance(o, dict) and isinstance(o.get("t"), (int, float))]
    if not ts:
        return "the usage log has no lines"
    if min(ts) > END:
        return f"the usage log starts {time.strftime('%Y-%m-%d', time.gmtime(min(ts)))}, after the window's end"
    if min(ts) > CUT:
        print(f"partial: the usage log starts {time.strftime('%Y-%m-%d', time.gmtime(min(ts)))}, inside the window", file=sys.stderr)
    return None


def agy_done(path):
    """How an agy worker's report first line ends (`· merged` or `· done`: that word, else ""), and its PR as OWNER/REPO#N:
    the one the first line numbers (just N when no link gives its repo), else the link on its `PR` line, else its first
    link (or "")."""
    if not path:
        return "", ""
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return "", ""
    line = text.split("\n", 1)[0].strip()
    if "·" not in line:
        return "", ""
    m = re.match(r"(?:pr\s+#\d+\s+)?(merged|done)\b", line.rsplit("·", 1)[-1].strip().lower())
    link = r"https?://[^/\s]+/([\w.-]+/[\w.-]+)/(?:pull|-/merge_requests)/(\d+)"
    links, own = re.findall(link, text), re.search(r"^\W*PR\b.*?" + link, text, re.M)
    if num := re.search(r"#(\d+)", line.rsplit("·", 1)[-1]):
        pr = next((f"{r}#{n}" for r, n in links if n == num.group(1)), num.group(1))
    else:
        pr = next((f"{r}#{n}" for r, n in ([own.groups()] if own else []) + links), "")
    return m.group(1) if m else "", pr


def agy_runs():
    """Gemini/agy runs from CACHE/agy/*.meta with .end, report done status and merged PR, transcript sends and pool-overlap flag."""
    d = os.path.join(CACHE, "agy")
    runs = []
    for f in sorted(glob.glob(os.path.join(d, "*.meta"))):
        try:
            m = json.load(open(f, encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if not isinstance(m, dict) or not isinstance(m.get("name"), str) or not isinstance(m.get("at"), (int, float)):
            continue
        if m["at"] > END:
            continue
        end = {}
        try:
            e = json.load(open(f[:-5] + ".end", encoding="utf-8"))
            if isinstance(e, dict):
                end = e
        except (OSError, ValueError):
            pass
        if end.get("status") == "NOT STARTED":
            continue
        end_at = end.get("at") if isinstance(end.get("at"), (int, float)) else None
        if end_at is not None and end_at > END:
            end_at, end = None, {}
        tr = f[:-5] + ".transcript.jsonl"
        nudges = (sum(1 for _, o in lines(tr) if isinstance(o, dict) and o.get("type") == "user"
                      and (o.get("origin") or {}).get("kind") == "peer") if os.path.exists(tr) else 0)
        done, pr = agy_done(m.get("report") or "")
        if done == "merged" and "#" not in pr and os.path.exists(tr):   # no link in the report: the last merge it asked approval for
            with open(tr, encoding="utf-8", errors="replace") as fh:
                asked = re.findall(r"Action: merge ([\w.-]+/[\w.-]+#\d+)", fh.read())
            pr = next((a for a in reversed(asked) if not pr or a.endswith("#" + pr)), pr)
        u0 = m.get("u0") if isinstance(m.get("u0"), int) and not isinstance(m.get("u0"), bool) else None
        u1 = end.get("u1") if isinstance(end.get("u1"), int) and not isinstance(end.get("u1"), bool) else None
        pool = "agy-claude" if str(m.get("model", "")).startswith("agy-") else "gemini"
        runs.append({
            "name": m["name"], "at": m["at"], "end_at": end_at, "root": m.get("root") or "", "wt": m.get("wt") or "",
            "done": bool(done), "merged": pr if done == "merged" else "", "nudges": nudges, "u0": u0, "u1": u1, "pool": pool,
            "overlapped": False,
        })
    # Mark any run whose [at, end_at) overlapped another run on the same pool (un-ended: bounded by AGY_TIMEOUT 2h).
    for i, a in enumerate(runs):
        a1 = a["end_at"] if a["end_at"] is not None else a["at"] + 7200
        for j, b in enumerate(runs):
            if i == j or a["pool"] != b["pool"]:
                continue
            b1 = b["end_at"] if b["end_at"] is not None else b["at"] + 7200
            if a["at"] < b1 and b["at"] < a1:
                a["overlapped"] = True
                break
    return runs


def pool_used(runs):
    """Percent points of the weekly Gemini pool used while RUNS were going: the rises between their start and end
    readings in time order, so overlapping runs count once and the weekly reset counts nothing. None: no readings.
    shortcut: another project's runs going at the same time count too, and a run continued by `agy-run send` spans its
    wait (merges() marks that figure `~`); log a reading per send to split them."""
    reads_, used, last, on = [], 0, 0, 0
    for r in runs:
        if r["pool"] == "gemini" and None not in (r["u0"], r["u1"], r["end_at"]):
            reads_ += [(r["at"], 1, r["u0"]), (r["end_at"], -1, r["u1"])]
    for _, step, u in sorted(reads_):
        if on:
            used += max(0, u - last)
        on, last = on + step, u
    return used if reads_ else None


def kinds(days=7):
    """Per kind, model and effort of the usage log's start lines in the window (swarm model pick KIND NAME): starts,
    joined (a session whose name hashes to the line's sess, started from it to that name's next start, plus its
    Supersedes: successors; or agy/NAME.meta for a Gemini/agy model; a Gemini start that has no run but a Claude session
    is a row of its own, model `gemini-…>opus`, effort the session's),
    USD (sum, median per start; `-` for flat-pool agy runs), the share whose `reply … done` the gate let through (a
    coordinator app session: whose turn ended on a line `done`; agy: report first line `· merged` or `· done`), handovers, nudges (cross-session messages in; agy: sends in its
    transcript), median minutes from start to done (agy: meta `at` to `.end` `at`), escalations
    (swarm session handover --escalate), advisor calls per start (median) and their USD sum, fallback (starts with
    `alt > 0`, `-` for single-value starts), and pool_pct (median weekly percent delta `u1 - u0` of non-overlapping agy
    runs; `~` when overlapping, `-` for Claude or unmeasured). KIND carries the start's size (build:L) when it had one
    and its advisor (build+fable) when it logged one. A start without sess (before the name was logged) is unjoined.
    With --project a start that joins only other projects' sessions is left out (a start line logs no root); one that
    joins none (a failed launch, a start without sess) stays, unjoined."""
    window(days)
    if gap := log_gap():   # empty rows would read as no starts: a measured zero
        if JSON:
            print(json.dumps({"unmeasured": gap, "rows": []}))
            return
        print(f"unmeasured: {gap}", file=sys.stderr)
        sys.exit(2)
    ss = stats()
    epoch = lambda ts: P(ts).timestamp() if ts else 0
    by_hash = {}
    for s in (stats(every=True) if PROJECT else ss).values():   # every project's, to tell another's start apart
        for n in s["names"]:
            by_hash.setdefault(hashlib.sha256(n.encode()).hexdigest()[:12], []).append(s)
    agy_by_hash = {}
    for r in agy_runs():
        agy_by_hash.setdefault(hashlib.sha256(r["name"].encode()).hexdigest()[:12], []).append(r)
    succ = {}
    for s in ss.values():
        succ.setdefault(s["sup"], []).append(s)
    groups, starts, escs = {}, log_lines("start"), log_lines("escalate")
    for i, o in enumerate(starts):
        if o["t"] < CUT:
            continue
        # A reused name: this start's sessions began from it (a minute of clock slack) to the name's next start.
        nxt = next((x["t"] for x in starts[i + 1:] if o.get("sess") and x.get("sess") == o["sess"]), float("inf"))
        model, effort = o.get("model", "?"), o.get("effort", "?")
        alt = o.get("alt") if isinstance(o.get("alt"), int) and not isinstance(o.get("alt"), bool) else None
        gem = model.startswith(("gemini-", "agy-"))
        ar = [r for r in agy_by_hash.get(o.get("sess"), []) if o["t"] - 60 <= r["at"] < nxt - 60] if gem else []
        if ar:
            if PROJECT_ROOT and not any(PROJECT_ROOT(r["root"]) for r in ar):
                continue
            g = [r for r in ar if not PROJECT_ROOT or PROJECT_ROOT(r["root"])][:1]
            e = sum(1 for x in escs if x.get("sess") and x.get("sess") == o.get("sess") and o["t"] <= x["t"] < nxt)
        else:
            g = [s for s in by_hash.get(o.get("sess"), []) if o["t"] - 60 <= epoch(s["ts0"]) < nxt - 60]
            if g and not any(s["sid"] in ss for s in g):   # the log has no root: a start joined to another project's sessions
                continue
            g = [ss[s["sid"]] for s in g if s["sid"] in ss]
            seen = {s["sid"] for s in g}
            for s in g:   # its successors (handovers), whatever they're named; g grows as it's walked
                for n in succ.get(s["sid"], []):
                    if n["sid"] not in seen:
                        seen.add(n["sid"]); g.append(n)
            # its --handover --escalate lines: sess hashes one of its sessions' names, logged from this start to the next
            hs = {o.get("sess")} | {hashlib.sha256(n.encode()).hexdigest()[:12] for s in g for n in s["names"]}
            e = sum(1 for x in escs if x.get("sess") and x.get("sess") in hs and o["t"] <= x["t"] < nxt)
            if gem:   # logged as Gemini, but no run started: a Claude session that made a request did the work
                w = next((s for s in g if s["model"] != "?"), None)
                model, effort, g = (f"{model}>{w['model']}", w["effort"] or effort, g) if w else (model, effort, [])
        kind = o.get("what", "?") + (f":{o['size']}" if o.get("size") in ("S", "L") else "")   # M: as configured
        kind += f"+{o['advisor']}" if o.get("advisor") and isinstance(o["advisor"], str) else ""   # a trial arm: build+fable
        groups.setdefault((kind, model, effort), []).append((o["t"], g, e, alt))
    out = ["kind\tmodel\teffort\tstarts\tjoined\tusd\tusd_median\tdone_share\thandovers\tnudges\tminutes_to_done\tescalations"
           "\tadvisor_calls_median\tadvisor_usd\tfallback\tpool_pct\trates"]
    for (kind, model, effort), rows in sorted(groups.items()):
        alts = [a for _, _, _, a in rows if a is not None]
        fallback = sum(1 for a in alts if a > 0) if alts else "-"
        if model.startswith(("gemini-", "agy-")) and ">" not in model:
            j = [g[0] for _, g, _, _ in rows if g]
            done_n = sum(1 for r in j if r["done"])
            mins = [(r["end_at"] - r["at"]) / 60 for r in j if r["done"] and r["end_at"] is not None and r["end_at"] >= r["at"]]
            clean = [r["u1"] - r["u0"] for r in j if r["u0"] is not None and r["u1"] is not None and r["u1"] >= r["u0"] and not r["overlapped"]]
            over = [r for r in j if r["u0"] is not None and r["u1"] is not None and r["u1"] >= r["u0"] and r["overlapped"]]
            if clean:
                m = statistics.median(clean)
                pool_pct = int(m) if m == int(m) else round(m, 1)
            elif over:
                pool_pct = "~"
            else:
                pool_pct = "-"
            out.append("\t".join(map(str, [kind, model, effort, len(rows), len(j), "-", "-",
                                           f"{done_n / len(j):.2f}" if j else "-", 0,
                                           sum(r["nudges"] for r in j),
                                           round(statistics.median(mins)) if mins else "-", sum(e for _, _, e, _ in rows),
                                           "-", "-", fallback, pool_pct, RATES_ID])))
        else:
            j = [(t, g) for t, g, _, _ in rows if g]
            cost = [sum(s["usd"] for s in g) for _, g in j]
            done = [min((s["done_at"] for s in g if s["done_at"]), default="") for _, g in j]
            mins = [(epoch(d) - t) / 60 for (t, _), d in zip(j, done) if d]
            out.append("\t".join(map(str, [kind, model, effort, len(rows), len(j), round(sum(cost), 2),
                                           round(statistics.median(cost), 2) if cost else "-",
                                           f"{len(mins) / len(j):.2f}" if j else "-",
                                           sum(1 for _, g in j for s in g if s.get("handoff")),
                                           sum(s["nudges"] for _, g in j for s in g),
                                           round(statistics.median(mins)) if mins else "-", sum(e for _, _, e, _ in rows),
                                           statistics.median(sum(s["adv"] for s in g) for _, g in j) if j else "-",
                                           round(sum((s["adv_usd"] for _, g in j for s in g), 0.0), 2),
                                           fallback, "-", RATES_ID])))
    if not JSON:
        print("\n".join(out))
        return
    head, *rows = [l.split("\t") for l in out]
    text = ("kind", "model", "effort", "rates")   # the rest are numbers, but for pool_pct's `~`
    print(json.dumps({"unmeasured": None, "rows": [
        {k: v if k in text or v == "~" else None if v == "-" else json.loads(v) for k, v in zip(head, r)} for r in rows]}))


def marks(days=28):
    """Per model id (as handoff.models keys it; a session's is the one most of its requests ran on), of the main-thread
    sessions that aren't a coordinator's: sessions, USD, peak context (median, p90), sessions the context watch told
    to hand off (soft_hits: the mark or the hard stop) and to stop (hard_hits), growth per request (the median over
    sessions of each one's median and mean increase). Then the successors of a `--handover --self` predecessor: how
    many, their first context B (median), their re-read R (context of the request after their first edit, minus B,
    median; one that compacted before that edit left out), and the mark that makes a useful token cheapest, B + R + sqrt(R^2 + 2R(B + g*r)), g the mean growth, r the
    model's cache write over cache read price (`-` with no successor that edited)."""
    window(days)
    med = lambda xs: round(statistics.median(xs)) if xs else "-"
    ss = stats()
    by = {}
    for s in ss.values():
        if s["mids"] and s["ctxs"] and not re.search(r'^(?:Act as a coordinator|You succeed "|Coordinate )', s["first"], re.M):
            by.setdefault(max(s["mids"], key=s["mids"].get), []).append(s)
    print("model\tsessions\tusd\tpeak_med\tpeak_p90\tsoft_hits\thard_hits\tg_med\tg_mean\tsuccessors\tbase_med\treread_med\tmark\trates")
    for m, rs in sorted(by.items(), key=lambda kv: -len(kv[1])):
        ds = [d for d in ([b - a for a, b in zip(s["ctxs"], s["ctxs"][1:]) if b > a] for s in rs) if d]
        peaks = sorted(s["peak"] for s in rs)
        succ = [s for s in rs if ss.get(s["sup"], {}).get("self_handover")]
        # a successor that compacted before its first edit has no re-read to measure
        R = med([s["ctxs"][min(s["edit"], len(s["ctxs"]) - 1)] - s["ctxs"][0] for s in succ
                 if s["edit"] is not None and (s["cut"] is None or s["edit"] < s["cut"])])
        B, g = med([s["ctxs"][0] for s in succ]), med([statistics.mean(d) for d in ds])
        r = usd(0, 0, 0, 1, m) / usd(0, 0, 1, 0, m)   # cache write over cache read, at the model's rates
        mark = round(B + R + (R * R + 2 * R * (B + g * r)) ** 0.5) if "-" not in (R, g) and R >= 0 else "-"
        print("\t".join(map(str, [m, len(rs), round(sum(s["usd"] for s in rs), 2), med(peaks),
                                  peaks[min(len(peaks) - 1, int(len(peaks) * .9))], sum(s["soft"] or s["hard"] for s in rs),
                                  sum(s["hard"] for s in rs), med([statistics.median(d) for d in ds]), g, len(succ), B, R,
                                  mark, RATES_ID])))


def chunks(days=7, *opts):
    """One row per chunk (sessions whose first prompt has `Chunk: KEY/N`, successors joined through Supersedes: and
    summed), or per session whose id or one of its names starts with --session PREFIX. Kind, effort and est come from the usage log's chunk line
    when one matches, else `?`. Then a `ratio` line per kind: the median act/est over its last 20 chunk lines."""
    if str(days).startswith("--"):
        days, opts = 7, (days,) + opts
    window(days)
    if gap := log_gap():   # the rows still measure the transcripts; only kind, effort, est and ratio are missing
        print(f"unmeasured: kind, effort, est and ratio ({gap})", file=sys.stderr)
    o_ = dict(zip(opts[::2], opts[1::2]))
    if "--session" in o_:   # the session and the predecessors its Supersedes: chain reaches (a handed-over chunk)
        groups, files = {}, {os.path.basename(f)[:8]: f for f in transcripts()}
        for f in files.values():
            p, s = o_["--session"], stat(f)
            if s and (os.path.basename(f).startswith(p) or any(n.startswith(p) for n in s["names"])):
                g = [s]
                while g[0]["sup"] in files and g[0]["sup"] not in {x["sid"] for x in g}:   # a cycle ends it, not a cap
                    p = stat(files[g[0]["sup"]])
                    if not p:
                        break
                    g.insert(0, p)
                groups[s["sid"]] = g
        # a predecessor keeps its name beside NAME-prev-K: it's counted in its successor's chain, not twice
        inner = {p["sid"] for g in groups.values() for p in g[:-1]}
        groups = {k: g for k, g in groups.items() if k not in inner}
    else:
        groups = {}
        for s in stats().values():
            if s["chunk"]:
                groups.setdefault(s["chunk"], []).append(s)
    logged = log_lines("chunk")
    own = set().union(*(s["done_t"] for g in groups.values() for s in g))
    pool = [o for o in logged if o["t"] not in own]   # the time match below is for sessions without their own `plan done`
    epoch = lambda ts: P(ts).timestamp()
    print("key\tchunk\tkind/model/effort\test\tact_K\tpeak\tcache_read\tout\tusd\tturns\tcompacts\thandoff\tminutes")
    for name, g in sorted(groups.items(), key=lambda kv: min(s["ts0"] for s in kv[1])):
        t0, t1 = min(s["ts0"] for s in g), max(s["ts1"] for s in g)
        act = sum(s["growth"] for s in g) / 1000
        # The line the chunk's own `swarm plan done` printed (its t), else, for one that ran none, by time (from the chunk's
        # start to an hour after its last request) and then by the closest act among lines no session printed.
        ts = set().union(*(s["done_t"] for s in g))
        hit = next((o for o in reversed(logged) if o["t"] in ts), None)
        if not hit:
            near = [o for o in pool if epoch(t0) <= o["t"] <= epoch(t1) + 3600]
            hit = min(near, key=lambda o: abs((o.get("act") or 0) - act), default={})
            if hit:
                pool.remove(hit)
        key, _, n = name.rpartition("/")
        print("\t".join(map(str, [key or "-", n, f"{hit.get('what', '?')}/{g[0]['model']}/{hit.get('effort', '?')}",
                                  hit.get("est", "?"), round(act), max(s["peak"] for s in g), sum(s["cr"] for s in g),
                                  sum(s["out"] for s in g), round(sum(s["usd"] for s in g), 2), sum(s["turns"] for s in g),
                                  sum(s["comp"] for s in g), ",".join(s["handoff"] for s in g if s.get("handoff")) or "none",
                                  round((epoch(t1) - epoch(t0)) / 60)])))
    print(f"rates\t{RATES_ID}")
    by = {}
    for o in log_lines("chunk"):
        if o.get("est") and isinstance(o.get("act"), (int, float)):
            by.setdefault(o.get("what", "?"), []).append(o["act"] / o["est"])
    for kind, rs in sorted(by.items()):
        print(f"ratio\t{kind}\t{statistics.median(rs[-20:]):.2f}\tn={len(rs[-20:])}")
    # chunk handovers with --escalate in the window (the chunk lines carry no session, so a count, not per chunk)
    e = sum(1 for o in log_lines("escalate") if o["t"] >= CUT and o.get("what") == "chunk")
    if e:
        print(f"escalations\t{e}")


def trial(days=28):
    """The planner trial's two arms side by side: tasks (`Session task:` KEY, successors joined) with any chunk
    session, and the rest. Per arm: finished units (merges, finished tickets, as `units`), median USD per unit (per
    task), tokens per unit, median peak, compactions per session, handoffs before/after a compaction, /code-review
    findings (ReportFindings) and runs per unit, and step-ins (human messages after the brief, `!` commands) per unit.
    ponytail: changed lines per unit, reverted commits and an external reviewer's findings per PR need the code host
    or the adapter, not transcripts: chunk 3b."""
    window(days)
    ss = stats()
    files = {os.path.basename(f)[:8]: f for f in transcripts()}
    rx = {k: re.compile(v) for k, v in UNITS.items() if k != "post"}
    tasks = {}
    for s in ss.values():
        if s["task"]:
            tasks.setdefault(s["task"], []).append(s)
    arms = {"planner": {}, "off": {}}
    for key, g in tasks.items():
        found = {k for s in g for k, _, _ in unit_hits(files[s["sid"]], rx)[0]}
        arms["planner" if any(s["chunk"] for s in g) else "off"][key] = (g, len(found))
    med = lambda xs: statistics.median(xs) if xs else 0
    rows = []
    for arm, ts in arms.items():
        ses = [s for g, _ in ts.values() for s in g]
        n = sum(u for _, u in ts.values())
        per = lambda v: round(v / n, 2) if n else "-"
        tot = lambda k: sum(s[k] for s in ses)
        hand = [s.get("handoff") for s in ses]
        # The median is over tasks that finished something; the total also charges unfinished tasks' cost.
        rows.append([len(ts), len(ses), n, round(med([sum(s["usd"] for s in g) / u for g, u in ts.values() if u]), 2),
                     per(tot("usd")), per(tot("out")), per(tot("cr")), per(tot("cw")), med([s["peak"] for s in ses]),
                     round(tot("comp") / len(ses), 2) if ses else "-", hand.count("before"), hand.count("after"),
                     per(tot("findings")), per(tot("reviews")), per(tot("steps"))])
    print("measure\tplanner\toff")
    names = ["tasks", "sessions", "units", "usd_per_unit_median", "usd_per_unit_total", "out_per_unit", "cache_read_per_unit",
             "cache_write_per_unit", "peak_median", "compacts_per_session", "handoffs_before", "handoffs_after",
             "findings_per_unit", "reviews_per_unit", "stepins_per_unit"]
    for i, m in enumerate(names):
        print(f"{m}\t{rows[0][i]}\t{rows[1][i]}")
    print(f"rates\t{RATES_ID}\t{RATES_ID}")


def splits(days=90):
    """The split trial (plans.md, Splitting a large build): one row per task whose `--plan KEY.md --check` printed
    `split: yes` and whose second part (`Chunk: KEY/2`) then ran. Part 1 is `KEY/1`, else the task's own sessions from the
    one that ran the check on (from the check on when another session ran it), so a design stage before it isn't counted.
    min_pr: from part 1's start to its first PR; usd: both parts' requests up to it, subagents' too; one_min: an estimate
    of one session doing both (part 1's time less its wait around part 2's end, plus part 2's, which ends at its done
    report, else its last commit); sooner: min_pr against it; seam: the last `Seam findings: N` part 1 wrote. `-` is
    unmeasured, as is all of a split with a part on Gemini (no Claude transcript). Then the medians beside the replay's,
    and from SPLIT_TRIAL splits with a PR on, keep or remove."""
    window(days)
    yes, files = {}, {}
    for f in transcripts():
        files[os.path.basename(f)[:8]] = f
        calls = {}
        with open(f, errors="replace") as fh:
            if "split: yes" not in fh.read():
                continue
        for ts, b in blocks_of(f):
            if b.get("type") == "tool_use" and b.get("name") == "Bash":
                m = PLAN_CHECK.search(str((b.get("input") or {}).get("command", "")))
                if m:
                    calls[b.get("id")] = m[1] or m[2]
            elif b.get("type") == "tool_result" and b.get("tool_use_id") in calls and not out_of(ts) \
                    and re.search(r"^split: yes ", text_of(b.get("content")), re.M):
                key = calls[b["tool_use_id"]]
                hit = (ts, os.path.basename(f)[:8])
                yes[key] = min(yes.get(key, hit), hit)
    ss = stats() if yes else {}
    epoch = lambda ts: P(ts).timestamp()
    rows, done, gemini = [], set(), 0
    agy = {r["name"]: r["at"] for r in agy_runs() if not PROJECT_ROOT or PROJECT_ROOT(r["root"])} if yes else {}
    print("key\tstart\tmin_pr\tusd\tone_min\tsooner\tseam\tpart1\tpart2")
    for key, (at, by) in sorted(yes.items(), key=lambda kv: kv[1]):
        ran = [s for s in ss.values() if s["ts1"] >= at]
        two = [s for s in ran if s["chunk"] == f"{key}/2"]
        own = [s for s in ran if not s["chunk"] and (s["task"] == key or key in s["names"]) and not s["first"].startswith("Coordinate ")]
        since = next((s["ts0"] for s in own if s["sid"] == by), at)
        one = [s for s in ran if s["chunk"] == f"{key}/1"] or [s for s in own if s["ts0"] >= since] or own
        if not one or not two:
            if any(agy.get(f"{key}-c{n}", 0) >= epoch(at) for n in (1, 2)):
                gemini += 1
                print("\t".join([key, at[:16], *"-----", *(",".join(s["sid"] for s in g) or "gemini" for g in (one, two))]))
            continue
        pr, seam, seen, opened = "", None, [], set()   # part 1's own lines
        for ts, b in sorted((x for s in one for x in blocks_of(files[s["sid"]])), key=lambda x: x[0]):
            seen.append(ts)
            if b.get("type") == "tool_use" and re.search(CLI + r"(?:pr|mr) create\b", str((b.get("input") or {}).get("command", ""))):
                opened.add(b.get("id"))
            if b.get("type") == "tool_result" and b.get("tool_use_id") in opened and ts >= at and not b.get("is_error") \
                    and re.search(r"/(?:pull|pulls|merge_requests|pull-requests)/\d+", text_of(b.get("content"))):
                pr = pr or ts
            if b.get("type") in ("text", "tool_use") and b.get("role") == "assistant":
                n = re.findall(r"Seam findings: (\d+)", b.get("text") or json.dumps(b.get("input"), ensure_ascii=False))
                seam = int(n[-1]) if n else seam
        t0, one_min, sooner = min(s["ts0"] for s in one), None, None
        cost = sum(c for s in one + two for ts, _, c in requests(files[s["sid"]], whole=True) if not pr or ts <= pr) + \
            sum(req_usd(r["u"], r["model"]) for s in one + two for _, reqs in sub_requests(files[s["sid"]], done)
                for r in reqs.values() if not pr or r["ts"] <= pr)
        if pr:
            mins = (epoch(pr) - epoch(t0)) / 60
            commit = max((ts for s in two for ts, b in blocks_of(files[s["sid"]]) if b.get("type") == "tool_use"
                          and re.search(r"\bgit\b.*\bcommit\b", str((b.get("input") or {}).get("command", "")))), default="")
            b0 = min(s["ts0"] for s in two)
            b1 = min(max((s["done_at"] for s in two), default="") or commit or max(s["ts1"] for s in two), pr)
            wait = epoch(min((t for t in seen if t > b1), default=b1)) - epoch(max((t for t in seen if t <= b1), default=b1))
            one_min = mins + (epoch(b1) - epoch(b0) - wait) / 60
            sooner = 100 * (1 - mins / one_min) if one_min > 0 else None
            rows.append((mins, cost, sooner, seam))
        show = lambda v, f="{:.1f}": "-" if v is None else f.format(v)
        print("\t".join([key, t0[:16], show(mins if pr else None), f"{cost:.2f}", show(one_min), show(sooner, "{:.0f}%"), show(seam, "{}"),
                         ",".join(s["sid"] for s in one), ",".join(s["sid"] for s in two)]))
    med = lambda i: statistics.median(v) if (v := [r[i] for r in rows if r[i] is not None]) else None
    if rows:
        print(f"median\t-\t{show(med(0))}\t{med(1):.2f}\t-\t{show(med(2), '{:.0f}%')}\t{show(med(3), '{:g}')}\t-\t-")
    print("replay\t-\t17.2\t11.58\t30.1\t43%\t3\t#675 + #674\n"
          "replay\t-\t31.8\t16.60\t44.8\t30%\t-\t#646, estimated")
    print(f"rates\t{RATES_ID}")   # the replay's usd are fixed figures, not priced by it
    blind = sum(r[3] is None for r in rows)
    left = f"; {gemini} more with a part on Gemini, not measured" if gemini else ""
    if len(rows) < SPLIT_TRIAL:
        print(f"trial: {len(rows)} of {SPLIT_TRIAL} splits with a PR, no recommendation yet{left}")
    elif med(2) is None or med(3) is None:
        print(f"trial: {len(rows)} splits, no recommendation: no {'time' if med(2) is None else 'seam count'} measured{left}")
    else:
        keep = med(2) >= 30 and med(3) <= 3
        print(f"recommend: {'keep' if keep else 'remove'} the split rule (keep needs a median of 30% sooner or more and 3 seam findings or fewer, the replay's)"
              + (f"; {blind} of {len(rows)} without a seam count" if blind else "") + left)


def blocks_of(f):
    """Main transcript F's content blocks as (timestamp, block with its message's role), a plain-text message as a text block."""
    for _, o in lines(f):
        c = (o.get("message") or {}).get("content") if isinstance(o, dict) and not o.get("isSidechain") else None
        for b in [{"type": "text", "text": c}] if isinstance(c, str) else c or []:
            if isinstance(b, dict):
                yield o.get("timestamp") or "", {**b, "role": o.get("type")}


SPLIT_TRIAL = 5   # splits before `splits` recommends (the design's trial)


def sleep_spans():
    """(log start, [(slept, woke)…]) from macOS's power log: a Sleep until the next full Wake, DarkWakes in it
    still asleep (the lid stays closed). No pmset (Linux): (inf, [])."""
    import subprocess
    try:
        out = subprocess.run(["pmset", "-g", "log"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
                             timeout=120).stdout
    except (OSError, subprocess.SubprocessError):
        return float("inf"), []
    since, spans, start = float("inf"), [], None
    for m in re.finditer(r"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d [+-]\d{4}) (\w+(?: \w+)*) *\t", out, re.M):
        t = datetime.strptime(m[1], "%Y-%m-%d %H:%M:%S %z").timestamp()
        since = min(since, t)
        if m[2] == "Sleep" and start is None:
            start = t
        elif m[2] in ("Wake", "Start") and start is not None:   # Start: a boot after it powered off asleep
            spans.append((start, t)); start = None
    if start is not None:
        spans.append((start, END))
    return since, spans


def waits(days=7, min_minutes=5):
    window(days)
    MIN = float(min_minutes)
    rows, done = [], set()
    for f in transcripts(every=True):   # a wake shows across projects: --project narrows the rows printed, not this
        sid = os.path.basename(f)[:8]
        keep = not PROJECT or PROJECT(f)
        pend, mine = {}, set()
        for _, o in lines(f):
            cp = copied(o, done, mine)
            ts = o.get("timestamp")
            if not ts or out_of(ts) or o.get("isSidechain"):
                continue
            c = (o.get("message") or {}).get("content")
            for b in c if isinstance(c, list) else []:
                if b.get("type") == "tool_use":
                    inp = b.get("input") or {}
                    if inp.get("run_in_background"):
                        continue
                    pend[b["id"]] = (ts, b.get("name"), inp.get("command") or inp.get("file_path") or json.dumps(inp)[:150])
                if b.get("type") == "tool_result" and b.get("tool_use_id") in pend:
                    t0, name, arg = pend.pop(b["tool_use_id"])
                    mins = (P(ts) - P(t0)).total_seconds() / 60
                    pd = o.get("permissionDecision") or {}
                    if mins >= MIN and not cp and name not in ("Monitor", "ScheduleWakeup", "Agent"):
                        rows.append((ts[:16], mins, keep, P(ts).timestamp(), [sid, t0[:16], f"{mins:.0f}", name, f"{pd.get('source')}/{pd.get('reasonType')}", clicked(pd), re.sub(r"\s+", " ", arg)[:160]]))
        done |= mine
    # A wait half of which the machine slept (pmset's log) is sleep, not a wait. Past that log (macOS keeps about a
    # week; none elsewhere) one ending in the same minute as waits in 2+ other sessions is the machine waking.
    # shortcut: the minute test misreads two sessions waking together or three answered in one minute by hand.
    since, spans = sleep_spans()
    woke = {}
    for end, _, _, _, r in rows:
        woke.setdefault(end, set()).add(r[0])
    tot = {"waits": 0, "minutes": 0, "sleep": 0, "sleep_minutes": 0}
    print("session\tts\tminutes\ttool\tdecision\tclicked\tinput\tsleep")
    for end, mins, keep, t1, r in rows:
        if not keep:
            continue
        slept = sum(max(0, min(b, t1) - max(a, t1 - mins * 60)) for a, b in spans)
        sl = slept >= mins * 30 or t1 < since and len(woke[end]) >= 3
        tot["sleep" if sl else "waits"] += 1; tot["sleep_minutes" if sl else "minutes"] += round(mins)
        print("\t".join(r + ["sleep" if sl else ""]))
    print(tot, file=sys.stderr)


def tools(days=7, *opts):
    """One row per main-thread tool call started in the window, of every session or those whose id or a name starts
    with --session PREFIX: start, seconds to its result (open: none by the window's end), outcome (deny: its
    permissionDecision rejected it, err, ok) and that decision's fields."""
    if str(days).startswith("--"):
        days, opts = 7, (days,) + opts
    window(days)
    pre = dict(zip(opts[::2], opts[1::2])).get("--session", "")
    if len(opts) % 2 or set(opts[::2]) - {"--session"}:
        sys.exit("tools [days=7] [--session PREFIX]")
    print("session\tts\ttool\tdur_s\toutcome\tdecision\tsource\treason_type\treason_code\tcategory\tclicked\targ")
    for f in transcripts():
        base = os.path.basename(f)
        # a raw-text test first: most transcripts can't hold the prefix, so they skip the JSON parse
        if pre and not base.startswith(pre):
            with open(f, errors="replace") as h:
                if pre not in h.read():
                    continue
        names, calls = [], {}
        for _, o in lines(f):
            if not isinstance(o, dict):
                continue
            if o.get("type") in ("agent-name", "custom-title"):
                names.append(o.get("agentName") or o.get("customTitle") or "")
            ts = o.get("timestamp") or ""
            if out_of(ts) or o.get("isSidechain"):
                continue
            c = (o.get("message") or {}).get("content")
            pd = o.get("permissionDecision") or {}
            for b in c if isinstance(c, list) else []:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "tool_use" and ts and b.get("id") not in calls:
                    inp = b.get("input") if isinstance(b.get("input"), dict) else {}
                    arg = inp.get("command") or inp.get("file_path") or inp.get("pattern") or json.dumps(inp, ensure_ascii=False)
                    calls[b.get("id")] = [base[:8], ts, b.get("name", ""), "", "open", "", "", "", "", "", "", clip(arg, 80)]
                elif b.get("type") == "tool_result" and (r := calls.get(b.get("tool_use_id"))) and r[4] == "open":
                    r[3] = round((P(ts) - P(r[1])).total_seconds(), 1) if ts else ""
                    r[4] = "deny" if pd.get("decision") == "reject" else "err" if b.get("is_error") else "ok"
                    r[5:10] = [str(pd.get(k) or "") for k in ("decision", "source", "reasonType", "reasonCode", "classifierCategory")]
                    r[10] = clicked(pd)
        if pre and not base.startswith(pre) and not any(n.startswith(pre) for n in names):
            continue
        for r in calls.values():
            r[1] = r[1][:19]   # kept whole until here for the duration's milliseconds
            print("\t".join(map(str, r)))


def bgtasks(regex=None, days=7):
    if not regex:
        sys.exit("usage: retro.py bgtasks REGEX [days=7]")
    window(days)
    RX = re.compile(regex)
    tot = {"launched": 0, "notified": 0, "silent": 0}
    for f in transcripts():
        sid, uses, tasks, last = os.path.basename(f)[:8], {}, {}, ""
        for s, o in lines(f):
            ts = o.get("timestamp") or ""
            if ts and ts[:19] > END_ISO:
                continue  # a notice after the window doesn't count
            if ts:
                last = ts
            if ts and ts < CUT_ISO:
                continue
            c = (o.get("message") or {}).get("content")
            for b in c if isinstance(c, list) else []:
                if b.get("type") == "tool_use" and b.get("name") == "Bash":
                    i = b.get("input") or {}
                    if i.get("run_in_background") and RX.search(i.get("command", "")):
                        uses[b["id"]] = (ts, i.get("command", "")[:90])
                if b.get("type") == "tool_result" and b.get("tool_use_id") in uses:
                    m = re.search(r"with ID: (\w+)", json.dumps(b.get("content")))
                    if m:
                        tasks[m.group(1)] = uses[b["tool_use_id"]] + (None,)
            notices = re.findall(r"<task-notification>.*?</task-notification>", s) or [s]  # one line can batch several
            for tid in list(tasks):
                for n in notices:
                    if tasks[tid][2] is None and f"<task-id>{tid}</task-id>" in n:
                        st = re.search(r"<status>(\w+)</status>", n)
                        ex = re.search(r"exit code (\d+)", n)
                        tasks[tid] = tasks[tid][:2] + ((ts or last, st.group(1) if st else "?", ex.group(1) if ex else "-"),)
        for tid, (t0, cmd, note) in tasks.items():
            tot["launched"] += 1
            if note:
                tot["notified"] += 1
                # a notice line without a timestamp is timed by the line before it
                took = f"{(P(note[0]) - P(t0)).total_seconds() / 60:.0f}m" if note[0] and t0 else "-"
                print(f"{sid}\t{t0[:16]}\t{note[1]}/exit {note[2]}\t{took}\t{cmd}")
            elif last and P(last).timestamp() >= END - 1800:
                # ponytail: "active in the window's last 30 min" stands in for "still running"; a live process check
                # would be exact but can't replay an old window
                tot["running"] = tot.get("running", 0) + 1
                print(f"{sid}\t{t0[:16]}\tNO NOTICE YET (session active {last[:16]}, likely still running)\t-\t{cmd}")
            else:
                tot["silent"] += 1
                print(f"{sid}\t{t0[:16]}\tSILENT (session last active {last[:16]})\t-\t{cmd}")
    print(tot, file=sys.stderr)


task_re = lambda k: re.compile(r"(?:Session task:|Work on|Task)\s+(?:https?://\S+/browse/)?" + k)
TASK = task_re(r"([A-Z][A-Z0-9]+-\d+)")   # lib.sh key_re's default; --project ROOT takes the project's (task())
ROOT = None   # --project's value when it is a path: task() reads that project's key_pattern
PROJECT_ARG = None   # --project's value as given
POSIX = {"[:upper:]": "A-Z", "[:lower:]": "a-z", "[:digit:]": "0-9", "[:alnum:]": "A-Za-z0-9", "[:alpha:]": "A-Za-z",
         "[:space:]": r"\s", "[:xdigit:]": "0-9A-Fa-f"}   # key_re's ERE classes, which Python reads as plain sets


def project_key(root):
    """The task key regex of the project at ROOT as lib.sh key_re gives it (config key_pattern, else the adapter's,
    else the default), or None when ROOT isn't a folder or the pattern isn't one Python reads."""
    import subprocess
    if not os.path.isdir(root):
        return None
    lib = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "lib.sh")
    try:
        k = subprocess.run(["bash", "-c", '. "$1" && cd "$2" && key_re "$(adapter_path .)"', "_", lib, root],
                           capture_output=True, text=True, timeout=30).stdout.strip()
        for c, py in POSIX.items():
            k = k.replace(c, py)
        return task_re(k) if k else None   # key_re wraps it in parentheses: group(1) is the key
    except (OSError, subprocess.SubprocessError, re.error):
        return None


_task = []


def task():
    """TASK, or the project's (project_key) under --project ROOT; worked out once, by the commands that read keys only
    (it runs the project's adapter)."""
    if not _task:
        _task.append(ROOT and project_key(ROOT) or TASK)
    return _task[0]


_keys = {}


def key_of(root):
    """task(), or with no --project ROOT (every project, the plugin scope) the key regex of the project at ROOT, a
    session's own (a project whose keys are session names), worked out once per root."""
    if ROOT or not root:
        return task()
    if root not in _keys:
        _keys[root] = project_key(root) or TASK
    return _keys[root]


def wrote_file(s, tool, path):
    """Notes session S's write of PATH, when it is in S's project: a report (a .md or .html made with Write, and later
    edits of it) in s["reports"], any other file as s["other"]. Replies and .claude/ files are neither."""
    # shortcut: a file a script or a Bash redirect wrote isn't seen; read commands if that shows up
    root = top = s.get("path")
    while top and top != "/" and not os.path.exists(top + "/.git"):   # a session may start in a subfolder
        top = os.path.dirname(top)
    root = top if top and top != "/" else root
    if not root or not path.startswith(root + "/") or re.search(r"/replies/.*\.(?:md|html)$", path):
        return
    rel = re.sub(r"^\.(?:claude/)?worktrees/[^/]+/", "", path[len(root) + 1:])
    if rel in s["reports"] or rel.startswith(".claude/"):
        return
    if tool == "Write" and re.search(r"\.(?:md|html)$", rel):
        s["reports"].append(rel)
    else:
        s["other"] = True


def subs_wrote_other(s):
    """Whether a subagent of session S wrote (or tried to) a file of S's project that isn't a report."""
    for f in glob.glob(f"{s['file'][:-6]}/subagents/*.jsonl"):
        for line, o in lines(f):
            if '"file_path"' in line or '"notebook_path"' in line:
                for name, path in file_writes(o).values():
                    wrote_file(s, name, path)
    return s["other"]


def file_writes(o):
    """The files transcript entry O's Write, Edit and NotebookEdit calls name: call id -> (tool, path)."""
    c = (o.get("message") or {}).get("content") if o.get("type") == "assistant" else None
    return {b.get("id"): (b["name"], str((b.get("input") or {}).get("file_path") or (b.get("input") or {}).get("notebook_path") or ""))
            for b in (c if isinstance(c, list) else [])
            if isinstance(b, dict) and b.get("type") == "tool_use" and b.get("name") in ("Write", "Edit", "NotebookEdit")}


def cases(*args):
    """The project's open friction cases, each with whether the file it names changed since the case was last seen (the
    last day, not the filing: a case seen again after a change wasn't fixed by it; days carry no time, so the same day counts)."""
    import subprocess
    root = os.path.realpath(ROOT) if ROOT else ""
    if args or not os.path.isdir(root):
        sys.exit("usage: retro.py cases --project ROOT  (ROOT: the project's folder)")
    fb = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "orchestrating-sessions", "feedback")
    p = subprocess.run([fb, "list", "--project"], cwd=root, stdout=subprocess.PIPE, text=True)
    if p.returncode:
        sys.exit(p.returncode)
    print("seen\tchanged\twhere\tpath\ttitle")
    for line in p.stdout.splitlines():
        n, _, path, title = line.split("\t", 3)
        with open(os.path.join(root, path), encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        where, seen = ((re.search(rf"^- {k}: (.*)$", text, re.M) or ["", ""])[1] for k in ("where", "seen"))
        days = re.findall(r"\d{4}-\d\d-\d\d", seen)
        print("\t".join([n, changed_since(root, where, max(days)) if days else "unknown", clip(where, 120), path, title]))


def changed_since(root, where, day):
    """The day and commit of the last change to the file WHERE starts with, when on DAY or later; else `no`, or
    `unknown` when WHERE names no file of ROOT's, now or in its history."""
    import subprocess
    where = where.strip().lstrip("`\"'(")
    name = re.split(r"[\s:`,;#]", where)[0].rstrip("\"').")
    full = os.path.normpath(os.path.join(root, os.path.expanduser(name)))
    if not name or os.path.isdir(full) and "/" not in name and re.search(r"\s\w", where):   # "docs say…": a word, not the folder
        return "unknown"
    d, at = (full, ".") if os.path.isdir(full) else os.path.split(full)
    if not os.path.isdir(d):   # its folder is gone too: the root's history has the deletion
        d, at = root, os.path.relpath(full, root)
    out = subprocess.run(["git", "-C", d, "--literal-pathspecs", "log", "-1", "--first-parent",   # a merged fix: the merge's day
                          "--no-show-signature", "--format=%cs %h", "--", at],
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout.strip()
    if not out and os.path.exists(full):
        out = time.strftime("%Y-%m-%d", time.localtime(os.path.getmtime(full))) + " (not in git)"
    return "unknown" if not out else out if out[:10] >= day else "no"


def replies(days=7):
    """Lost replies: task sessions (first prompt "Work on KEY", or "Session task: KEY") idle > 6 h that never wrote
    replies/<KEY>* (Write/Edit on it, a Bash command that names it after `>`, mv, cp, tee, sed -i or python, or the
    reply tool's report with key KEY, or its done reply with key KEY, which files the text). Without --project ROOT
    each session's key is by its own project's key pattern (key_of). KEY is the task key or the key without the project's prefix (the folder name
    and a dash: proj-fix-x writes replies/fix-x.md), not another task's longer key (x-s2 for x) nor a folder; the write
    may be any session's of the same project folder during this one's life, or come from a successor (Supersedes: its id, transitively), and a session is open while any of that chain is.
    One whose prompt asks for no reply and that wrote only new reports (.md, .html) in its project owes none: `report`."""
    window(days)
    tot = {"task": 0, "wrote": 0, "lost": 0, "open": 0, "report": 0}
    untasked = 0
    ss, writes = [], []   # pass 1: every project's transcripts, since another session's write excuses one of ours
    for f in transcripts(every=True):
        s = dict(file=f, sid=os.path.basename(f)[:8], key=None, first="", last="", name="", sup="", root="",
                 counted=not PROJECT or PROJECT(f), ask=False, reports=[], other=False)
        rep, files = {}, {}   # tool_use_id -> the reply's key; -> (tool, path) of a file it writes
        for line, o in lines(f):
            ts = o.get("timestamp") or ""
            if ts and ts[:19] > END_ISO:
                break  # replaying an old window: what came after it doesn't count
            s["first"] = s["first"] or ts
            s["last"] = ts or s["last"]
            s["name"] = o.get("agentName") or s["name"]
            if not s["root"] and isinstance(o.get("cwd"), str):
                s["path"] = re.sub(r"/\.(?:claude/)?worktrees/.*", "", o["cwd"])
                s["root"] = os.path.basename(s["path"])
            m = o.get("message") or {}
            if s["key"] is None and o.get("type") == "user" and not o.get("isSidechain") and not o.get("isMeta"):
                c = m.get("content")
                txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in c or [] if isinstance(b, dict))
                if txt.startswith("<") and "<cross-session-message" not in txt:
                    continue  # a slash command or caveat line, not the first prompt
                if "<cross-session-message" not in txt and (k := key_of(s.get("path")).search(txt[:400])):
                    s["key"] = k.group(1)
                elif txt.strip():
                    s["key"] = ""  # the first prompt names no task: not a task session
                if txt.strip():
                    s["sup"] = (SUP.search(txt) or [None, ""])[1]
                    # "no reply needed" and "don't reply" ask for none; "don't reply until it's done" does
                    said = re.sub(r"\b(?:no|do not|don['’]t|without an?|without) reply\b(?! (?:until|till|before|unless))", "", txt, flags=re.I)
                    s["ask"] = bool(re.search(r"\brepl(?:y|ies)\b|\breport back\b", said, re.I))
            if (rep or files) and o.get("type") == "user" and (o.get("permissionDecision") or {}).get("decision") != "reject":
                for b in m.get("content") if isinstance(m.get("content"), list) else []:
                    if isinstance(b, dict) and b.get("tool_use_id") in rep and not b.get("is_error"):
                        writes.append((ts, "key", rep[b["tool_use_id"]], "", s))
                    if isinstance(b, dict) and b.get("tool_use_id") in files and not b.get("is_error"):
                        wrote_file(s, *files[b["tool_use_id"]])
            if o.get("type") == "assistant" and ('"file_path"' in line or '"notebook_path"' in line):
                files.update(file_writes(o))
            if o.get("type") == "assistant" and ("replies/" in line or '"report"' in line or '"done"' in line):
                for b in m.get("content") if isinstance(m.get("content"), list) else []:
                    i = (b.get("input") or {}) if isinstance(b, dict) and b.get("type") == "tool_use" else {}
                    # the reply tool's report writes replies/<key>.md (no key: the session's task key) once it is sent;
                    # a done reply with key and no report files its text there (register.tsx, implicit) unless to a peer
                    to = str(i.get("to") or "").strip()   # register.tsx trims to and key
                    implicit = i.get("done") and str(i.get("key") or "").strip() and "artifact" not in i and \
                        (not to or re.search(r"-coordinator(-next)?$", to))
                    if i and str(b.get("name")).endswith("__reply") and (i.get("report") or implicit) and i.get("key", s["key"]):
                        rep[b.get("id")] = i.get("key", s["key"])
                    fp, cmd = str(i.get("file_path", "")), str(i.get("command", ""))
                    if "replies/" in fp + cmd:
                        writes.append((ts, "text", fp, cmd, s))
        ss.append(s)
    by_sup = collections.defaultdict(list)
    for s in ss:
        if s["sup"]:
            by_sup[s["sup"]].append(s)

    def short(x):
        return x["key"].removeprefix(x["root"] + "-") if x["root"] else x["key"]
    every_key = {k for x in ss if x["key"] for k in (x["key"], short(x))}

    def wrote(s, keys):
        """A write of replies/<one of keys>[-suffix] during s's life, by s or another session of its project."""
        longer = [k2[len(k):] for k2 in every_key - keys for k in keys if k2.startswith(k + "-")]   # x-s2 is another task's, not x's
        path = (rf"replies/(?:{'|'.join(map(re.escape, keys))})(?![\d/])"   # ABC-12 isn't ABC-123; replies/x/ is a folder
                + (rf"(?!(?:{'|'.join(map(re.escape, longer))})(?![\w-]))" if longer else ""))
        for w in writes:
            if not (s["first"] <= w[0] <= s["last"]) or (w[4] is not s and w[4]["root"] != s["root"]):
                continue
            if w[1] == "key":
                if w[2] in keys:
                    return True
                continue
            fp, cmd = w[2], w[3]
            # shortcut: `cp replies/KEY… elsewhere`, or a script that reads the reply and writes another file,
            # still counts as a write; parse the command if that shows up
            if re.search(path, fp) or \
                    re.search(rf"(>\s*|\b(?:mv|cp|tee|sed\s+-i)\b[^\n]*)\S*{path}", cmd) or \
                    re.search(rf"open\([^)]*{path}[^)]*,\s*['\"][wa]", cmd) or \
                    (re.search(r"\.write(?:_text)?\(|writeFile", cmd) and re.search(path, cmd)):
                return True
        return False

    def chain(s, seen):
        """s and its successors through Supersedes:, each once."""
        if s["sid"] in seen:
            return
        seen.add(s["sid"])
        yield s
        for n in by_sup.get(s["sid"], []):
            yield from chain(n, seen)

    for s in ss:
        key = s["key"]
        if not s["counted"] or not key:
            untasked += s["counted"] and key == ""
            continue
        tot["task"] += 1
        links = list(chain(s, set()))
        keys = {k for x in links if x["key"] for k in (x["key"], short(x))}
        if any(wrote(x, keys) for x in links):
            tot["wrote"] += 1
        elif any(x["last"] and P(x["last"]).timestamp() > END - 6 * 3600 for x in links):
            tot["open"] += 1  # ponytail: active in the last 6 h stands in for "still working"
        elif any(x["reports"] for x in links) and not any(x["ask"] or x["other"] or subs_wrote_other(x) for x in links):
            tot["report"] += 1
            print(f"report in the project, no reply asked: {s['sid']} {key} {next(x['reports'][0] for x in links if x['reports'])}", file=sys.stderr)
        else:
            tot["lost"] += 1
            print(f"{s['sid']}\t{key}\t{s['last'][:16]}\t{s['name']}\texpected replies/{key}.md")
    print(tot, file=sys.stderr)
    if untasked and not tot["task"]:
        hint = ("ROOT's key_pattern was read" if task() is not TASK else
                "ROOT's key_pattern couldn't be read" if ROOT else "a key_pattern this can't see? Pass --project ROOT")
        print(f"note: {untasked} sessions in the window, none named a task by {task().pattern}: {hint}.", file=sys.stderr)


# What a handoff entry waits on, from its last wording; the first that matches. ponytail: keyword buckets, read the
# top rows by wait to see what they miss.
BUCKETS = [("user decision", r"\b(your call|decid|decision|approv|on you|asks? (you|the user)|yes/no|which (one|of))"),
           ("human review", r"\breview"), ("release", r"\b(release|deploy|plugin-release|publish)"),
           ("cleanup ask", r"\b(clean ?up|delete|prune|remove|archive)"), ("fault", r"\b(fail|broken|bug|error|crash|stuck)"),
           ("outside person", r"\b(waits? (on|for)|waiting (on|for)|asked|reply from|answer from|ping)")]
slug_of = lambda x: re.sub(r"^-+|-+$", "", re.sub(r"[^A-Za-z0-9._-]+", "-", x))[:60]  # pending's SLUG
# `pending`'s `ends`: a heading that ends the entries even with none above it
LOG_HEAD = re.compile(r"##+ *([Ll]og|[Aa]rchived?|[Dd]one|[Rr]esolved|[Hh]istory) *([(0-9].*|:? *)$")
HLINE = re.compile(r"^- (\d{4}-\d\d-\d\d \d\d:\d\d) \(([^)]*)\) (.*)$")


def handoff(days=28):
    """Each handoff entry (pending.file, else the state folder's pending.md, of every coordinated root a transcript ran in) open at the window's end or
    resolved in it, its rounds merged (open and archived files): its wait
    (first wording to resolved, or to the window's end), blocker bucket, rewordings, rounds (resolved more than once:
    recurring), reason unknown, detail and history sizes, and the transcript reads of its files (tokens ~ chars/4,
    sessions). stderr: totals, wait by bucket, and entries whose history was read against the rest."""
    window(days)
    cwds, reads, files = set(), [], list(transcripts())
    for f in files:  # a transcript's cwd is on its first lines
        for _, o in lines(f):
            if o.get("cwd"):
                cwds.add(o["cwd"])
                break
    rootset = {}
    for c in cwds:
        d = c
        while d not in ("/", ""):
            cfg = os.path.join(d, ".claude", "coordination.local.json")
            if os.path.isfile(cfg):
                try:
                    rel = (json.load(open(cfg)).get("pending") or {}).get("file")
                except Exception:
                    rel = None
                # unset: the state folder's pending.md, where setup puts it (lib.sh proj_dir; the adapter cats it)
                dflt = os.path.join(STATE, "projects", re.sub(r"[^A-Za-z0-9]", "-", os.path.realpath(d)), "pending.md")
                if rel or os.path.isfile(dflt):
                    rootset[d] = os.path.expanduser(rel) if rel else dflt  # relative: to the root; absolute or ~ kept
                break
            d = os.path.dirname(d)
    # reads of the entries' files: a Read of one, or a Bash command naming one (cat, sed, grep) or running
    # `swarm pending history LABEL`, with its output's size. A history read is noted as `history:SLUG`.
    dirs = sorted({os.path.basename(rel[:-3]) + s + "/" for rel in rootset.values() for s in ("", "-archive")})
    HIST = re.compile(r"(?:--pending-history|\bpending history)\s+(?!--)(['\"]?)(.+?)\1(?:\s+--last\b|\s*$|\s*[|;&])")
    for f in files if dirs else []:
        sid, pend = os.path.basename(f)[:8], {}
        for line, o in lines(f):
            if out_of(o.get("timestamp")) or not (pend or "pending-history" in line or "pending history" in line or any(d in line for d in dirs)):
                continue
            for b in (o.get("message") or {}).get("content") or []:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "tool_use" and b.get("name") in ("Read", "Bash"):
                    i = b.get("input") or {}
                    p = str(i.get("file_path") or i.get("command") or "")
                    if m := HIST.search(p):
                        p = "history:" + slug_of(m.group(2))
                    if p.startswith("history:") or any(d in p for d in dirs):
                        pend[b.get("id")] = p
                elif b.get("type") == "tool_result" and b.get("tool_use_id") in pend:
                    r = o.get("toolUseResult")
                    r = r if isinstance(r, dict) else {}
                    body = r["file"].get("content") if isinstance(r.get("file"), dict) else r.get("stdout")
                    reads.append((sid, pend.pop(b["tool_use_id"]), len(str(body or "")) // 4))
    print("root\tstate\tlabel\tadded\tresolved\twait_d\tbucket\trewordings\trounds\treason\tdetail_b\thistory_b\treads\tread_tok\treaders")
    rows = []
    for root, rel in sorted(rootset.items()):
        D = os.path.join(root, rel[:-3])
        A, DN = D + "-archive", os.path.basename(D)
        slugs = {os.path.basename(h)[:-len(".history.md")] for h in glob.glob(f"{D}/*.history.md") + glob.glob(f"{A}/*.history.md")}
        # An open entry with no history (pending.file unset: no hook keeps one): a row from its line alone, added on
        # its date, one round, rewordings unknown (-). Entries and LABEL as `pending`'s awk.
        try:
            body = open(D + ".md", errors="replace").read().split("\n")[1:]
        except OSError:
            body = []
        ents, on = [], False
        for x in body:
            x = x.replace("\t", " ")
            if x.startswith("- "):
                on = True
                ents.append(x[2:])
            elif x.startswith("#") and (on or LOG_HEAD.match(x)):   # a plain line between entries is skipped, as parsePending does
                break
        for e in ents:
            m = re.match(r"(\d{4}-\d\d-\d\d) (.*)", e)
            label = re.match(r"(.*?)(?: \(|:|$)", m.group(2) if m else e).group(1)
            slug = slug_of(label)
            if not m or slug in slugs or (t0 := datetime.strptime(m.group(1), "%Y-%m-%d").timestamp()) > END:
                continue
            wait = (END - t0) / 86400
            bucket = next((n for n, rx in BUCKETS if re.search(rx, e, re.I)), "other")
            det = f"{D}/{slug}.md"
            mine = [(sd, t) for sd, pth, t in reads if f"{DN}/{slug}." in pth]
            rows.append(("open", bucket, wait, None, 1, "", None))  # no history to read: out of the read/unread split
            print("\t".join(map(str, [os.path.basename(root), "open", label, m.group(1), "", f"{wait:.1f}", bucket, "-", 1,
                                      "", os.path.getsize(det) if os.path.exists(det) else 0, 0, len(mine),
                                      sum(x[1] for x in mine), ",".join(sorted({x[0] for x in mine}))])))
        # one entry per slug: its archived rounds and its open one, lines after the window's end left out
        for slug in sorted(slugs):
            hs = [h for h in (f"{A}/{slug}.history.md", f"{D}/{slug}.history.md") if os.path.exists(h)]
            hl = sorted(m.groups() for h in hs for m in map(HLINE.match, open(h, errors="replace")) if m)
            ep = lambda t: datetime.strptime(t, "%Y-%m-%d %H:%M").timestamp()  # history times are local
            hl = [x for x in hl if ep(x[0]) <= END]
            if not hl:
                continue
            res = [x for x in hl if x[2].startswith("resolved: ")]
            state = "resolved" if hl[-1][2].startswith("resolved: ") else "open"
            if state == "resolved" and ep(res[-1][0]) < CUT:
                continue  # resolved before the window: last runs counted it
            words = [x[2] for x in hl if not x[2].startswith("resolved: ")]
            rounds = len(res) + (state == "open")
            # the wait: each round's first wording to its resolve, the open one to END
            wait, t0 = 0.0, None
            for t, _, x in hl:
                if t0 is None:
                    t0 = ep(t)
                if x.startswith("resolved: "):
                    wait, t0 = wait + ep(t) - t0, None
            wait = (wait + (END - t0 if t0 is not None else 0)) / 86400
            bucket = next((n for n, rx in BUCKETS if words and re.search(rx, words[-1], re.I)), "other")
            why = res[-1][2][len("resolved: "):] if state == "resolved" else ""
            det = next((p for p in (f"{D}/{slug}.md", f"{A}/{slug}.md") if os.path.exists(p)), "")
            at = [f"{DN}{s}/{slug}." for s in ("", "-archive")]  # open then, archived now: both
            mine = [(s, t, ".history.md" in p or p == "history:" + slug) for s, p, t in reads if p == "history:" + slug or any(a in p for a in at)]
            label = open(hs[-1], errors="replace").readline()[2:].rsplit(": history", 1)[0]
            rows.append((state, bucket, wait, len(words) - rounds, rounds, why, any(x[2] for x in mine)))
            print("\t".join(map(str, [os.path.basename(root), state, label, hl[0][0][:10], res[-1][0] if state == "resolved" else "",
                                      f"{wait:.1f}", bucket, max(0, len(words) - rounds), rounds,
                                      clip(why, 120), os.path.getsize(det) if det else 0, sum(map(os.path.getsize, hs)),
                                      len(mine), sum(x[1] for x in mine), ",".join(sorted({x[0] for x in mine}))])))
    med = lambda xs: f"{statistics.median(xs):.1f}" if xs else "-"
    print({"entries": len(rows), "open": sum(r[0] == "open" for r in rows), "unknown_reason": sum(r[5] == "unknown" for r in rows),
           "recurring": sum(r[4] > 1 for r in rows)}, file=sys.stderr)
    for b in sorted({r[1] for r in rows}):
        w = [r[2] for r in rows if r[1] == b]
        print(f"bucket\t{b}\t{len(w)} entries\tmedian wait {med(w)} d\ttotal {sum(w):.1f} d", file=sys.stderr)
    for read in (True, False):
        g = [r for r in rows if r[6] == read]
        print(f"history {'read' if read else 'unread'}\t{len(g)} entries\tmedian wait {med([r[2] for r in g])} d\t"
              f"median rewordings {med([r[3] for r in g if r[3] is not None])}\trecurring {sum(r[4] > 1 for r in g)}", file=sys.stderr)


def triggers(sid, days=7):
    window(days)
    fs = [f for r in roots() for f in glob.glob(f"{r}/*/{sid}*.jsonl")]
    if len(fs) > 1:
        sys.exit(f"{len(fs)} transcripts match {sid}: " + " ".join(os.path.basename(f)[:13] for f in fs))
    if by_name := not fs:  # a session name (swarm coord live prints names): every transcript in the window that
        # held it, NAME-next or NAME-prev-K: a coordinator's handovers rename each predecessor, so the name spans many
        base = re.sub(r"-next$", "", re.sub(r"-prev-\d+$", "", sid))
        tag = re.compile(rf'"(?:agentName|customTitle)":"{re.escape(base)}(?:-prev-\d+|-next)?"')
        fs = [f for f in transcripts() if tag.search(open(f, errors="replace").read())]
    if not fs:
        sys.exit(f"0 transcripts match {sid}")
    agg, seen = {}, set()
    for f in sorted(fs, key=os.path.getmtime):
        triggers_of(f, agg, seen)
    for k, (w, n, d) in sorted(agg.items(), key=lambda x: -x[1][2]):
        print(f"{sid}\t{k}\twakes={w}\trequests={n}\tusd={d:.2f}\tper_wake={d / max(w, 1):.2f}\trates={RATES_ID}")
    if by_name or len(fs) > 1:   # a name always says how many it summed: one is no longer the old newest-only count
        print(f"{len(fs)} sessions: " + " ".join(os.path.basename(f)[:8] for f in sorted(fs)), file=sys.stderr)


def triggers_of(f, agg, seen):
    """Add one transcript's wakes, requests and USD by trigger to agg. seen (line uuids, request ids) spans the
    transcripts summed, so history a resume or fork copied counts once."""
    cur = "other"
    for _, o in lines(f):
        ts = o.get("timestamp") or ""
        if out_of(ts) or o.get("isSidechain") or o.get("uuid") in seen:
            continue
        if o.get("uuid"):
            seen.add(o["uuid"])
        t, m = o.get("type"), o.get("message") or {}
        c = m.get("content")
        if t == "system" and o.get("subtype") == "scheduled_task_fire":
            cur = "cron"; agg.setdefault(cur, [0, 0, 0.0])[0] += 1
        if t == "user" and not o.get("toolUseResult"):
            txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in c or [] if b.get("type") == "text")
            k = None
            if "<task-notification>" in txt: k = "bgtask"
            elif "cross-session-message" in txt: k = "xmsg"
            elif txt and not txt.startswith("<") and not o.get("isMeta"): k = "human"
            if k:
                cur = k; agg.setdefault(cur, [0, 0, 0.0])[0] += 1
        if t == "assistant" and o.get("requestId") not in seen:
            seen.add(o.get("requestId"))
            u = m.get("usage") or {}
            a = agg.setdefault(cur, [0, 0, 0.0])
            a[1] += 1
            a[2] += req_usd(u, m.get("model"))


CARD = "Coordinated session (session-orchestration)"  # the reply card's first words (hooks/reply-card.txt)
PLUGIN_MD = re.compile(r"session-orchestration/(?:\S*/)?(skills/[\w-]+|features|messages|terminals)/([\w.-]+\.md)\b")
STATUS_CMD = re.compile(r"[\w.]-status\b|(?<![\w.-])swarm\s+(?:status|session|approval|coord|inbox|plan|config|pending|report|notices)\b")  # session-status, a project's own (proj-status) or swarm AREA; not a --status flag
WATCH_RUN = re.compile(r"\s--watch\b|(?:swarm|-status)\s+status\s+watch\b")
OUTPUT = re.compile(r"/tasks/(\w+)\.output\b")  # a background Bash's output file


def doc_part(path):
    """The part of the context a read Markdown file is: skill (the orchestrating-sessions SKILL.md), coord_docs (the
    plugin's other skill files), feature_docs (features/, messages/, terminals/) or project_docs; None if not Markdown."""
    m = PLUGIN_MD.search(path)
    if m:
        if m.group(1) == "skills/orchestrating-sessions" and m.group(2) == "SKILL.md":
            return "skill"
        return "coord_docs" if m.group(1).startswith("skills") else "feature_docs"
    return "project_docs" if path.endswith(".md") else None


def kind_of(first, name, coord):
    """context-watch.sh's session kinds from the first prompt (coordinator, subcoordinator, chunk, review, task), with retro and other
    told apart; a session with neither a task nor retro that opened the pane (COORD "pane"), or, unnamed or named as a
    coordinator, ran the status command with --start, --changes, --watch, --owner or --successor (COORD "flags",
    lib.sh's coord_re) is a coordinator (a task or a plugin's worker that tests session-status isn't)."""
    if re.search(r'^(?:Act as a coordinator|You succeed "[A-Za-z0-9._-]+" \([0-9a-f]{8}\))', first, re.M):
        return "coordinator"
    if re.match(r"\s*Coordinate +[A-Z][A-Z0-9]*-\d+([^0-9]|$)", first):
        return "subcoordinator"
    if re.search(r"^Chunk: [^/\n]+/[A-Za-z0-9]+", first, re.M):
        return "chunk"
    if re.search(r"^Session task: \S+ review([.,;:!)]|$)", first, re.M):
        return "review"
    if re.match(r"\s*([Ww]ork on |Task [^\s:]+( \(|:)|[A-Z][A-Z0-9]+-\d+:)", first) or re.search(r"^Session task: ", first, re.M):
        return "task"
    if re.search(r"R&D run|(rnd|retro)-weekly|<command-name>/?(session-orchestration:)?(rnd|retro)<", first) or name.startswith(("rnd", "retro-weekly")):
        return "retro"
    return "coordinator" if coord == "pane" or coord and (not name or COORD_NAME.search(name)) else "other"


COORD_NAME = re.compile(r"(?:^|-)coordinator(-prev-\d+|-next)?$")
COORD_FLAG = re.compile(r"\s--(?:start|changes|watch|owner|successor)\b|(?:swarm|-status)\s+(?:coord\s+(?:start|successor)|status\s+(?:changes|watch|owner))\b")


def coord_of(coord, nm, cmd):
    """kind_of's COORD after a call of tool NM (a Bash command CMD): "pane" once open_pane ran, else "flags" once a
    coordinator's status flag did."""
    if nm == "mcp__session-orchestration__open_pane":
        return "pane"
    return coord or (nm == "Bash" and STATUS_CMD.search(cmd) and COORD_FLAG.search(cmd) and "flags") or ""


def call_label(nm, cmd, path):
    """A tool call's name in Start's split: Bash by its program (swarm with its area and sub, a status command with its first flag), Read by the
    file's name (`output`: a background command's), any other tool by its own (an MCP tool's last part)."""
    if nm == "Bash":
        w = re.split(r"[\s;&|()]+", re.sub(r"^\s*(\w+=\S*\s+)*", "", cmd).strip())  # env assignments before the program dropped
        prog = os.path.basename(w[0]) if w else ""
        flag = next((x for x in w[1:] if x.startswith("--")), "") if STATUS_CMD.search(prog) else " ".join(x for x in w[1:3] if re.fullmatch(r"[a-z][a-z-]*", x)) if prog == "swarm" else ""
        return f"Bash {prog} {flag}".strip()
    if nm == "Read":
        return "Read " + ("output" if OUTPUT.search(path) else os.path.basename(path))
    return nm.split("__")[-1]


def scan(f):
    """A main transcript: its requests ([context, output, ts]), what reached the context ([part, chars, what, the
    request it first reached, tokens]: each request's growth less the previous output, split by characters over what
    arrived since; a rest item's what names its tool call or hook, card, msg, notification, prompt or text), the tool
    calls each request made (call_label), counts per kind of load, the request before the first typed prompt after
    the first one, the request after the status watcher was armed, a coordinator app session's first turn's last request,
    the Start context's tokens in the first request, and whether it's a `-p` run."""
    reqs, items, pending, calls, bg, seen, n, made = [], [], [], {}, set(), set(), {}, {}
    first = name = coord = ""
    typed, watch, turn, test, entry, ctx, lost, injected = None, None, None, False, "", "", False, 0
    add = lambda part, chars, what="": pending.append([part, chars, what])
    count = lambda k, v=1: n.__setitem__(k, n.get(k, 0) + v)
    for _, o in lines(f):
        if o.get("isSidechain"):
            continue
        test = test or o.get("entrypoint") == "sdk-cli"
        entry = entry or o.get("entrypoint") or ""
        t, a, m = o.get("type"), o.get("attachment") or {}, o.get("message") or {}
        c = m.get("content")
        if t == "agent-name":
            name = o.get("agentName") or name
        elif a:
            at = a.get("type")
            if at == "deferred_tools_record":  # the schemas a ToolSearch loaded (their text is here, not in its result)
                names = {e.get("name") for e in a.get("entries") or [] if isinstance(e, dict)}
                count("sendmessage_schema", "SendMessage" in names)
                count("reply_schema", "mcp__session-orchestration__reply" in names)
                if names:
                    add("schemas", len(json.dumps(a)), "reply" if names == {"mcp__session-orchestration__reply"} else "")
            elif at == "invoked_skills":  # a compaction put the skill back
                for s in a.get("skills") or []:
                    ours = "orchestrating-sessions" in s.get("name", "")
                    count("skill_reinject", ours)
                    add("skill" if ours else "rest", len(s.get("content", "")), "" if ours else "text")
            elif at == "hook_additional_context":
                body = json.dumps(a.get("content", ""))
                count("card", CARD in body)
                if "Start context, part" in body:   # start-inject.sh's text
                    ctx = ctx or "injected"
                    injected += 0 if reqs else len(body)
                add("rest", len(body), "card" if CARD in body else "hook")
            elif at == "hook_cancelled" and "start-inject.sh" in str(a.get("command", "")):
                lost = True   # a part of the Start context never arrived (its hook was cancelled)
            elif at == "queued_command" and "<cross-session-message" in str(a.get("prompt", "")):
                count("msgs"); count("mid_turn")
                add("rest", len(str(a.get("prompt", ""))), "msg")
        elif t == "user":
            blocks = [b for b in c if isinstance(b, dict)] if isinstance(c, list) else []
            txt = c if isinstance(c, str) else "".join(b.get("text", "") for b in blocks if b.get("type") == "text")
            results = [b for b in blocks if b.get("type") == "tool_result"]
            if isinstance(c, str):
                msg = c.startswith("Another Claude session sent a message")
                count("msgs", msg)
                add("rest", len(c), "msg" if msg else "notification" if "<task-notification>" in c else "prompt")
            if txt.strip() and not results and not o.get("isMeta") and first_of(first, txt) != first:
                first = txt
            elif first and typed is None and txt != first and said(o, txt) == "human" \
                    and not txt.startswith(("Coordinator pane", "Approval pane")):  # the pane's prompts
                typed = len(reqs) - 1
            for b in results:
                part, what = calls.get(b.get("tool_use_id"), ("rest", "result"))
                rt = b.get("content")
                rt = rt if isinstance(rt, str) else "".join(x.get("text", "") for x in rt or [] if isinstance(x, dict))
                mm = re.search(r"with ID: (\w+)", rt) if part == "status" else None
                if mm:
                    bg.add(mm.group(1))  # its output, read later, is status output too
                add(part, len(rt), what)
            for b in blocks:
                if b.get("type") == "text":
                    tx = b.get("text", "")
                    ours = tx.startswith("Base directory for this skill:") and "orchestrating-sessions" in tx.split("\n", 1)[0]
                    count("skill_load", ours)
                    add("skill" if ours else "rest", len(tx), "load" if ours else "text")
        elif t == "assistant":
            rid = o.get("requestId")
            if rid and rid not in seen and m.get("model") != "<synthetic>":  # a synthetic one (an API error) has no usage
                seen.add(rid)
                u = m.get("usage") or {}
                items += [it + [len(reqs)] for it in pending]
                pending.clear()
                reqs.append([ctx_of(u),
                             u.get("output_tokens", 0), o.get("timestamp") or ""])
            if turn is None and entry == "sdk-ts" and m.get("stop_reason") == "end_turn":
                turn = len(reqs) - 1   # the coordinator app watches for it: no --watch, its Start is its first turn
            for b in c if isinstance(c, list) else []:
                if not isinstance(b, dict) or b.get("type") != "tool_use":
                    continue
                nm, inp = b.get("name", ""), b.get("input") or {}
                cmd, p = str(inp.get("command", "")), str(inp.get("file_path", ""))
                out = OUTPUT.search(cmd if nm == "Bash" else p)
                docs = [(d, os.path.basename(x)) for x in ([p] if nm == "Read" else re.findall(r"\S+\.md\b", cmd) if nm == "Bash" else [])
                        for d in [doc_part(x)] if d]
                # shortcut: a cat of several files counts as its first one's part; split it if such reads turn up at Start
                part, what = docs[0] if docs and (nm == "Read" or re.search(r"\b(cat|sed|head|tail|awk)\b", cmd)) else ("rest", "")
                if part == "rest" and ((nm == "Bash" and STATUS_CMD.search(cmd)) or (out and out.group(1) in bg)):
                    part = "status"
                part = "schemas" if nm == "ToolSearch" else part
                if watch is None and nm == "Bash" and STATUS_CMD.search(cmd) and WATCH_RUN.search(cmd):
                    watch = len(reqs)  # this call's request is len(reqs) - 1: the next one is the first after it
                coord = coord_of(coord, nm, cmd)
                count("worker_md", part == "coord_docs" and what == "worker.md")
                count("sendmessage_call", nm == "SendMessage")
                count("reply_call", nm == "mcp__session-orchestration__reply")
                label = call_label(nm, cmd, p)
                made.setdefault(len(reqs) - 1, []).append(label)
                calls[b.get("id")] = (part, label if part == "rest" else what)
    tot = {}
    for it in items:
        tot[it[3]] = tot.get(it[3], 0) + it[1]
    for it in items:
        i = it[3]
        grow = reqs[i][0] - reqs[i - 1][0] - reqs[i - 1][1] if i > 0 else 0
        share = round(grow * it[1] / tot[i]) if grow > 0 and tot[i] else 0
        # The card rides on a task's early tool call, whose growth carries context no line records (reminders,
        # attachments): its share took that too (3.6K for a ~0.7K card). Capped at its size (≥ 3 chars a token).
        it.append(min(share, it[1] // 3) if it[2] == "card" else share)
    return dict(kind=kind_of(first, name, coord), reqs=reqs, items=items, made=made, n=n, typed=typed, watch=watch, test=test, entry=entry or "-",
                turn=turn, injected=round(injected / 2.4),   # hook text runs about 2.4 characters a token
                start_ctx="cancelled" if lost else ctx or "none")


def started(days):
    """The main transcripts whose first request falls in the window, scanned; `-p` runs left out."""
    window(days)
    for f in transcripts():
        s = scan(f)
        if s["reqs"] and not s["test"] and not out_of(s["reqs"][0][2]):
            yield os.path.basename(f)[:8], s


START_PARTS = ["skill", "coord_docs", "feature_docs", "project_docs", "schemas", "status"]


def start(days=7):
    """One row per coordinator that started in the window: its entrypoint (claude-desktop, cli: the harness base
    differs), its Start's requests, the context at the first request (base) and after Start, Start's own increment
    (after_start - base), and what Start added by part (tokens; rest: model output, small reads, hook text); then the medians.
    injected: the Start context's tokens (its characters / 2.4), already in base, so a part of neither increment nor rest.
    Start ends at the request after the status watcher was armed, the one before the first typed prompt after the
    first, or a coordinator app session's first turn's end, whichever comes first; with none, at request 15. Medians: over all, then per entrypoint when several.
    Then the targets, then what fills rest and reqs, as means per Start (so the rest rows add up to the mean rest):
    `rest LABEL tokens` by tool call (call_label), hook text, card, msg, notification, prompt, text, the model's
    output and `unrecorded` (growth no line names), most first; `calls LABEL calls requests` for every tool call
    Start made and `(none)` for a request with none (a turn's end: the next request is a wake). start_ctx: the
    Start context start-inject.sh gives the first prompt `injected`, `cancelled` (a part's hook was cancelled: Start
    ran without it), or `none` (not injected: a project with its own status command, or an old plugin)."""
    print("session\tstarted\tentry\treqs\tbase\tafter_start\tincrement\t" + "\t".join(START_PARTS) + "\trest\tinjected\tstart_ctx")
    rows, rest, made, ctxs = [], {}, {}, []
    for sid, s in started(days):
        if s["kind"] != "coordinator":
            continue
        reqs = s["reqs"]
        ends = [e for e, least in ((s["watch"], 1), (s["typed"], 1), (s["turn"], 0)) if e is not None and e >= least]
        end = min(min(ends) if ends else 14, len(reqs) - 1)
        parts = [sum(x[4] for x in s["items"] if x[0] == p and x[3] <= end) for p in START_PARTS]
        row = [end + 1, reqs[0][0], reqs[end][0], reqs[end][0] - reqs[0][0]] + parts + [reqs[end][0] - reqs[0][0] - sum(parts), s["injected"]]
        rows.append((s["entry"], row))
        ctxs.append((s["entry"], s["start_ctx"]))
        print("\t".join(map(str, [sid, reqs[0][2][:16], s["entry"]] + row + [s["start_ctx"]])))
        mine = {"output": sum(r[1] for r in reqs[:end])}
        for x in s["items"]:
            if x[0] == "rest" and x[3] <= end:
                mine[x[2]] = mine.get(x[2], 0) + x[4]
        mine["unrecorded"] = row[-2] - sum(mine.values())
        for k, v in mine.items():
            rest[k] = rest.get(k, 0) + v
        for i in range(end + 1):
            ls = s["made"].get(i) or ["(none)"]
            for k in set(ls):
                c = made.setdefault(k, [0, 0])
                c[0] += ls.count(k)
                c[1] += 1
    med = lambda xs: sorted(xs)[len(xs) // 2] if xs else 0
    entries = sorted({e for e, _ in rows})
    groups = ["all"] + (entries if len(entries) > 1 else [])
    for e in groups:
        rs = [r for x, r in rows if e in ("all", x)]
        print("\t".join(map(str, ["median", f"n={len(rs)}", e] + [med([r[i] for r in rs]) for i in range(len(START_PARTS) + 6)])))
    # each median against its target (SKILL.md, protocol): over/target, so the furthest over shows
    for e in groups:
        rs = [r for x, r in rows if e in ("all", x)]
        for name, part, limit in START_TARGETS:
            v = med([part(r) for r in rs])
            print("\t".join(map(str, ["target", e, name, v, limit, f"{'over' if v > limit else 'ok'} {round(100 * v / limit)}%"])))
        lost = sum(1 for x, c in ctxs if e in ("all", x) and c == "cancelled")   # a count, not a median: none may lose it
        print("\t".join(map(str, ["target", e, "start_ctx_cancelled", lost, 0, "over" if lost else "ok"])))
    k = len(rows) or 1
    for name, v in sorted(rest.items(), key=lambda kv: -kv[1]):
        print(f"rest\t{name}\t{round(v / k)}")
    for name, (c, r) in sorted(made.items(), key=lambda kv: (-kv[1][1], -kv[1][0], kv[0])):
        print(f"calls\t{name}\t{c / k:.1f}\t{r / k:.1f}")


# Start's targets: (name, the row's value, at most). Row: reqs base after_start increment, START_PARTS, rest, injected.
START_TARGETS = [("increment", lambda r: r[3], 23000), ("reqs", lambda r: r[0], 6), ("skill", lambda r: r[4], 5000),
                 ("coord_docs", lambda r: r[5], 3500),  # asking.md, read at Start by design
                 ("feature_docs", lambda r: r[6], 500), ("project_docs", lambda r: r[7], 6000), ("schemas", lambda r: r[8], 2600),
                 ("status+rest", lambda r: r[9] + r[10], 7000)]


LOADS = ["msgs", "mid_turn", "skill_load", "skill_reinject", "worker_md", "card", "sendmessage_schema", "reply_schema",
         "sendmessage_call", "reply_call"]


def loads(days=7):
    """One row per session kind, over sessions that started in the window: sessions, those with messages, then counts
    of messages (mid-turn too), orchestrating-sessions skill loads and compaction re-injects, worker.md reads, reply
    cards, SendMessage and reply schema loads and calls, and the median tokens of a skill load, a card and a reply
    schema load (only reply in its ToolSearch), over those after the first request (one before it has no growth to
    measure)."""
    agg = {}
    for _, s in started(days):
        a = agg.setdefault(s["kind"], {"sessions": 0, "with_msgs": 0, "tok": {"load": [], "card": [], "reply": []}})
        a["sessions"] += 1
        a["with_msgs"] += s["n"].get("msgs", 0) > 0
        for k in LOADS:
            a[k] = a.get(k, 0) + s["n"].get(k, 0)
        for x in s["items"]:
            # by part too: a rest item's what is its call's label, and the reply tool's is `reply`
            if {"load": "skill", "card": "rest", "reply": "schemas"}.get(x[2]) == x[0] and x[3] > 0:
                a["tok"][x[2]].append(x[4])
    med = lambda xs: sorted(xs)[len(xs) // 2] if xs else "-"
    # reply: card_tok + reply_tok, against its 1K target (SKILL.md, protocol); `-` with neither measured
    print("kind\tsessions\twith_msgs\t" + "\t".join(LOADS) + "\tskill_tok\tcard_tok\treply_tok\treply\treply_target")
    for k, a in sorted(agg.items(), key=lambda kv: -kv[1]["sessions"]):
        m = [med(a["tok"][t]) for t in ("load", "card", "reply")]
        r = sum(x for x in m[1:] if x != "-") if m[1:] != ["-", "-"] else "-"
        t = "-" if r == "-" else f"{'over' if r > 1000 else 'ok'} {round(r / 10)}%"
        print("\t".join(map(str, [k, a["sessions"], a["with_msgs"]] + [a[x] for x in LOADS] + m + [r, t])))


def doc_key(p):
    """A read doc's name across checkouts: the path under plugins/ (a worktree's or the cache's too), replies/ or
    memory/, else the path with ~ for home."""
    p = re.sub(r"/\.(?:claude/)?worktrees/[^/]+/", "/", p)
    p = re.sub(r"/plugins/cache/[^/]+/([^/]+)/[^/]+/", r"/plugins/\1/", p)  # cache/MARKET/PLUGIN/VERSION/
    for k in ("/plugins/", "/replies/", "/memory/"):
        if k in p:
            return ("" if k == "/plugins/" else k[1:]) + p.split(k)[-1]
    return "~" + p[len(HOME):] if p == HOME or p.startswith(HOME + "/") else p


READS_COLS = ["reads", "rereads", "first_tok", "carried", "edited", "ref", "coord", "other"]


def reads(days=7):
    """One row per Markdown doc a Read tool call returned in the window's main transcripts: reads, whole re-reads of a
    doc already read since the last compaction, first-send tokens (result chars / 2.6, the prose ratio) and the tokens
    carried: re-sent on each request after the one that first sent it, until a compaction (an upper bound: Claude Code
    may clear old results sooner; a doc the compaction put back as a file attachment carries on, not a read), split by
    whether the session also edited the doc and by coordinator (and subcoordinator) vs other sessions; most carried
    first, then a `total` row. stderr: sessions, requests, cache reads, the carried share, reads whole and partial.
    shortcut: Read tool calls only, not a doc cat or sed through Bash (scan() has that match); add it if such reads
    turn up in the top rows' sessions."""
    window(days)
    docs, tot = {}, collections.Counter()
    for f in transcripts():
        events, pending, seen, edited = [], {}, set(), set()
        first = name = ""
        coord, early = False, False
        for _, o in lines(f):
            ts = o.get("timestamp") or ""
            if o.get("isSidechain") or ts[:19] > END_ISO:
                continue
            # a read before the window still rides on the window's requests: kept, but neither it nor those requests count
            early = ts < CUT_ISO if ts else early
            t, m = o.get("type"), o.get("message") or {}
            c = m.get("content")
            if t == "agent-name":
                name = o.get("agentName") or name
            if o.get("isCompactSummary") or (t == "system" and o.get("subtype") == "compact_boundary"):
                events.append(None)
                continue
            a = o.get("attachment") or {}
            if a.get("type") == "file" and str(a.get("filename", "")).endswith(".md"):
                fc = a.get("content")
                fc = (fc.get("file") or {}).get("content", "") if isinstance(fc, dict) else str(fc or "")
                events.append(("file", early, doc_key(a["filename"]), len(str(fc)) / 2.6))
            if t == "user" and not o.get("isMeta"):
                txt = c if isinstance(c, str) else "".join(b.get("text", "") for b in c or [] if isinstance(b, dict) and b.get("type") == "text")
                first = first_of(first, txt) if txt.strip() else first
            if t == "assistant" and o.get("requestId") and o["requestId"] not in seen and m.get("model") != "<synthetic>":
                seen.add(o["requestId"])
                tot["cache_read"] += 0 if early else (m.get("usage") or {}).get("cache_read_input_tokens", 0)
                events.append(("req", early))
            for b in c if isinstance(c, list) else []:
                if not isinstance(b, dict):
                    continue
                nm, inp = b.get("name", ""), b.get("input") or {}
                p = str(inp.get("file_path", ""))
                if b.get("type") == "tool_use":
                    cmd = str(inp.get("command", ""))
                    coord = coord_of(coord, nm, cmd)
                    if nm in ("Edit", "Write", "MultiEdit"):
                        edited.add(doc_key(p))
                    elif nm == "Read" and p.endswith(".md"):
                        pending[b.get("id")] = (doc_key(p), bool(inp.get("offset") or inp.get("limit")))
                elif b.get("type") == "tool_result" and b.get("tool_use_id") in pending:
                    if b.get("is_error"):
                        pending.pop(b["tool_use_id"])
                        continue
                    r = b.get("content")
                    s = r if isinstance(r, str) else "".join(x.get("text", "") for x in r or [] if isinstance(x, dict))
                    events.append(("read", early) + pending.pop(b["tool_use_id"]) + (len(s) / 2.6,))
        if not any(e and e[0] == "req" and not e[1] for e in events):
            continue
        tot["sessions"] += 1
        who = "coord" if kind_of(first, name, coord) in ("coordinator", "subcoordinator") else "other"
        live, fresh, read = [], [], set()  # fresh: sent first by the next request, carried from the one after
        for e in events:
            if e is None:
                live, fresh, read = [], [], set()
            elif e[0] == "req":
                tot["reqs"] += not e[1]
                for k, tok in live if not e[1] else []:
                    d = docs[k]
                    d["carried"] += tok; d["edited" if k in edited else "ref"] += tok; d[who] += tok
                live += fresh; fresh = []
            elif e[0] == "file":
                docs.setdefault(e[2], collections.Counter()); fresh.append(e[2:])
            else:
                _, pre, k, part, tok = e
                d = docs.setdefault(k, collections.Counter())
                if not pre:
                    d["reads"] += 1; d["first_tok"] += tok; tot["partial" if part else "whole"] += 1
                    d["rereads"] += k in read and not part
                read.add(k); fresh.append((k, tok))
    total = collections.Counter()
    print("doc\t" + "\t".join(READS_COLS))
    for k, d in sorted(docs.items(), key=lambda kv: -kv[1]["carried"]):
        if not d["reads"] and not d["carried"]:
            continue  # read before the window, compacted away before it
        total.update(d)
        print("\t".join([k] + [str(round(d[c])) for c in READS_COLS]))
    print("\t".join(["total"] + [str(round(total[c])) for c in READS_COLS]))
    print(f"sessions {tot['sessions']} requests {tot['reqs']} cache_read {tot['cache_read']} carried_share "
          f"{round(total['carried'] / max(tot['cache_read'], 1), 3)} whole {tot['whole']} partial {tot['partial']}", file=sys.stderr)


def img_src(url, base):
    """An image under the .md's folder becomes a data: URI, so the page stays one self-contained file. Only there,
    and only an image: a report may quote untrusted text, and ![x](~/.ssh/id_rsa) mustn't embed the key."""
    path = os.path.realpath(os.path.join(base, url))
    mime = mimetypes.guess_type(path)[0] or ""
    if not (path.startswith(base + os.sep) and mime.startswith("image/") and os.path.isfile(path)):
        return url
    return f"data:{mime};base64," + base64.b64encode(open(path, "rb").read()).decode()


# a link or image URL: http(s), mailto or relative; never javascript: or another scheme
URL = r'((?:https?://|mailto:|(?![A-Za-z][\w+.-]*:))[^)"\s]+)'


def inline(t, base="."):
    # code spans out first (a token each), so markup inside one stays literal and markup around one still matches
    spans = []
    def hold(m):
        spans.append(f"<code>{html.escape(m[1], quote=False)}</code>"); return f"\0{len(spans) - 1}\0"
    t = html.escape(re.sub(r"`([^`]+)`", hold, t), quote=False)
    t = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", t)
    t = re.sub(r"(?<![*\w])\*([^*\s][^*]*)\*(?!\w)", r"<em>\1</em>", t)
    t = re.sub(r'!\[([^\]]*)\]\(' + URL + r'\)', lambda m: f'<img alt="{m[1].replace(chr(34), "&quot;")}" src="{img_src(html.unescape(m[2]), base)}">', t)
    t = re.sub(r'\[([^\]]+)\]\(' + URL + r'\)', r'<a href="\2">\1</a>', t)
    return re.sub(r"\0(\d+)\0", lambda m: spans[int(m[1])], t)


CSS = """
:root{--bg:#fbfbf9;--fg:#1d1d1b;--mut:#5f5f5a;--acc:#2f5d8a;--line:#deded8;--code:#efefea;--q:#f3f1ea}
@media (prefers-color-scheme:dark){:root{--bg:#18191b;--fg:#e6e6e2;--mut:#a0a09a;--acc:#8ab4e0;--line:#34363a;--code:#26282c;--q:#222428}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:15px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
main{max-width:980px;margin:0 auto;padding:32px 16px 80px}
h1{font-size:26px;margin:0 0 12px}h2{font-size:20px;margin:40px 0 8px;padding-top:12px;border-top:1px solid var(--line)}
h3{font-size:16.5px;margin:28px 0 6px;color:var(--acc)}
code{background:var(--code);padding:1px 5px;border-radius:4px;font:13px ui-monospace,SFMono-Regular,Menlo,monospace;word-break:break-word}
ul,ol{padding-left:22px;margin:6px 0}li{margin:4px 0}
pre{background:var(--code);padding:10px 12px;border-radius:6px;overflow-x:auto}pre code{padding:0;background:none;word-break:normal}
blockquote{margin:8px 0;padding:8px 12px;background:var(--q);border-left:3px solid var(--acc);border-radius:4px}
table{border-collapse:collapse;width:100%;margin:10px 0;font-size:14px;display:block;overflow-x:auto}
th,td{border:1px solid var(--line);padding:6px 8px;text-align:left;vertical-align:top}th{background:var(--code)}
a{color:var(--acc)}p{margin:8px 0}img{max-width:100%}figure{margin:12px 0}figcaption{color:var(--mut);font-size:13px}
"""


def md2html(src, dst):
    """ponytail: covers only the Markdown subset the reports use (headings, lists, quotes, tables, images, inline);
    swap for a real converter if they grow."""
    lines_ = open(src, encoding="utf-8").read().split("\n")
    out, i, title = [], 0, "Report"
    base = os.path.dirname(os.path.realpath(src))  # relative image paths are the .md's
    il = lambda t: inline(t, base)
    while i < len(lines_):
        l = lines_[i]
        if not l.strip():
            i += 1; continue
        m = re.match(r"(#{1,4}) (.*)", l)
        if m:
            n = len(m.group(1))
            if n == 1: title = m.group(2)
            out.append(f"<h{n}>{il(m.group(2))}</h{n}>"); i += 1; continue
        if l.startswith("|"):
            rows = []
            while i < len(lines_) and lines_[i].startswith("|"):
                # GFM: a \| is a pipe inside the cell, code span too, not a cell break
                row = re.sub(r"^\||(?<!\\)\|$", "", lines_[i].strip())
                rows.append([c.strip().replace("\\|", "|") for c in re.split(r"(?<!\\)\|", row)]); i += 1
            h, body = rows[0], [r for r in rows[1:] if not re.match(r"^[-: ]+$", "".join(r))]
            out.append("<table><thead><tr>" + "".join(f"<th>{il(c)}</th>" for c in h) + "</tr></thead><tbody>"
                       + "".join("<tr>" + "".join(f"<td>{il(c)}</td>" for c in r) + "</tr>" for r in body) + "</tbody></table>")
            continue
        if l.lstrip().startswith("```"):
            code, i = [], i + 1
            while i < len(lines_) and not lines_[i].lstrip().startswith("```"):
                code.append(lines_[i]); i += 1
            out.append("<pre><code>" + html.escape("\n".join(code), quote=False) + "</code></pre>"); i += 1; continue
        if re.match(r"\d+\. ", l):
            # numbered list, one level; indented continuation lines join the previous item
            items = []
            while i < len(lines_) and lines_[i].strip() and (re.match(r"\d+\. ", lines_[i]) or lines_[i].startswith(" ")):
                mm = re.match(r"\d+\. (.*)", lines_[i])
                if mm: items.append(mm.group(1))
                else: items[-1] += " " + lines_[i].strip()
                i += 1
            out.append("<ol>" + "".join(f"<li>{il(t)}</li>" for t in items) + "</ol>"); continue
        if re.match(r"\s*- ", l):
            # nested list by indent; continuation lines (indented, not a bullet) join the previous item
            items = []
            while i < len(lines_) and lines_[i].strip() and (re.match(r"\s*- ", lines_[i]) or lines_[i].startswith(" ")):
                s = lines_[i]
                mm = re.match(r"(\s*)- (.*)", s)
                if mm:
                    items.append([len(mm.group(1)), mm.group(2)])
                elif s.strip().startswith(">"):
                    if isinstance(items[-1][-1], list):  # the quote's next line: the same box
                        items[-1][-1][1] += " " + s.strip()[1:].strip()
                    else:
                        items[-1].append(["quote", s.strip()[1:].strip()])
                else:
                    items[-1][1] += " " + s.strip()
                i += 1
            buf, stack = [], []
            for it in items:
                ind = it[0]
                while stack and ind < stack[-1]:
                    buf.append("</li></ul>"); stack.pop()
                if not stack or ind > stack[-1]:
                    buf.append("<ul>"); stack.append(ind)
                else:
                    buf.append("</li>")
                buf.append("<li>" + il(it[1]))
                for q in it[2:]:
                    buf.append(f"<blockquote>{il(q[1])}</blockquote>")
            while stack:
                buf.append("</li></ul>"); stack.pop()
            out.append("".join(buf).replace("<ul></li>", "<ul>"))
            continue
        if l.startswith(">"):
            q = []
            while i < len(lines_) and lines_[i].startswith(">"):
                q.append(lines_[i][1:].strip()); i += 1
            out.append("<blockquote>" + il(" ".join(q)) + "</blockquote>"); continue
        m = re.fullmatch(r"!\[([^\]]*)\]\([^)\s]+\)", l.strip())
        if m:  # an image alone on its line: a figure, its alt text the caption
            cap = f"<figcaption>{il(m[1])}</figcaption>" if m[1] else ""
            out.append(f"<figure>{il(l.strip())}{cap}</figure>"); i += 1; continue
        # the first line is always the paragraph's, so a line no rule above takes (`#3879 …`) can't stall the loop
        p, i = [l.strip()], i + 1
        while i < len(lines_) and lines_[i].strip() and not re.match(r"(#{1,4} |\||\s*- |>|\s*```|\d+\. )", lines_[i]):
            p.append(lines_[i].strip()); i += 1
        out.append("<p>" + il(" ".join(p)) + "</p>")
    # the generator mark: reply's done report refuses a page without it (a pandoc page lost dark mode)
    open(dst, "w", encoding="utf-8").write(f"<!doctype html><html lang=en><head><meta charset=utf-8><meta name=generator content=retro.py><meta name=viewport content='width=device-width,initial-scale=1'>"
                         f"<title>{html.escape(title)}</title><style>{CSS}</style></head><body><main>{''.join(out)}</main></body></html>")


PLUGIN = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or f"{HOME}/.local/state", "session-orchestration")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or f"{HOME}/.cache", "session-status")


def swarm_map():
    """swarm.tsv: each `swarm AREA SUB` as its words, with the option it had under session-status ("" for status)."""
    with open(f"{PLUGIN}/skills/orchestrating-sessions/swarm.tsv") as fh:
        return dict(l.rstrip("\n").split("\t") for l in fh)


def swarm_uses(cmd, table):
    """The swarm.tsv words a Bash command runs, in either spelling (its longest match: `session queue list`, not `session queue`)."""
    hit = set()
    for args in re.findall(r"(?<![\w.-])swarm[\"']?\s+([^|;&\n]*)", cmd):
        w = re.split(r"[\s\"'()`]+", args)
        hit.add(next((k for n in (3, 2, 1) if (k := " ".join(w[:n])) in table), ""))
    for args in re.findall(r"(?<![\w.-])session-status[\"']?\s+(--[^|;&\n]*)", cmd):
        olds = [(len(o), k) for k, o in table.items() if o and re.match(re.escape(o).replace("FILE", r"\S+") + r"(?![\w-])", args)]
        hit.add(max(olds)[1] if olds else "")
    return hit - {""}


def inventory():
    """What the plugin has, from its own files: {(kind, name)}. kind: press, tool, skill, doc, flag (a swarm AREA SUB), config."""
    reg = open(f"{PLUGIN}/hooks/register.tsx", errors="replace").read()
    keys = re.search(r"BUILTIN_KEYS: Record<string, string> = \{([\s\S]*?)\n\}", reg)
    extra = re.search(r"USAGE_EXTRA = \[([^\]]*)\]", reg)
    labels = re.findall(r"'([^']+)'", (keys.group(1) if keys else "") + (extra.group(1) if extra else ""))
    labels += re.findall(r"label: '([^']+)'", reg[:reg.find("BUILTIN_KEYS")])  # FIXES, spread into BUILTIN_KEYS
    slug = lambda s: re.sub(r"^-|-$", "", re.sub(r"[^a-z0-9]+", "-", s.lower()))
    inv = {("press", slug(s)) for s in labels}
    secs = re.search(r"USAGE_SECTIONS = \[([^\]]*)\]", reg)
    inv |= {("press", f"{p}-{slug(s)}") for s in re.findall(r"'([^']+)'", secs.group(1) if secs else "") for p in ("fold", "unfold", "card")}
    tools = re.search(r"const TOOLS\b[^=]*= \[([\s\S]*?)\n\]", reg)  # registered in a loop: their name lines
    inv |= {("tool", t) for t in re.findall(r"^\s+name: '([a-z_]+)'", tools.group(1) if tools else "", re.M)}
    inv |= {("skill", d) for d in os.listdir(f"{PLUGIN}/skills") if os.path.isfile(f"{PLUGIN}/skills/{d}/SKILL.md")}
    inv |= {("doc", os.path.basename(f)) for f in glob.glob(f"{PLUGIN}/**/*.md", recursive=True)
            if os.path.basename(f) not in ("SKILL.md", "README.md")}
    inv |= {("flag", k) for k in swarm_map()}
    lib = open(f"{PLUGIN}/lib.sh", errors="replace").read()
    cfg = lib.partition("\nconfig() {")[2].partition("\n  esac")[0]   # config()'s first case: its key lines
    inv |= {("config", k) for ks in re.findall(r"^\s+([a-z_.|]+)\) ;;", cfg, re.M) for k in ks.split("|")}
    return inv


FAULTS = ("block", "refuse", "relay", "wake", "error")  # lib.sh usage's telemetry=full kinds


def usage(days=30):
    """Each feature with its uses in the window and first-seen date; `unused` when 0 uses and it existed all window.
    Uses: the pane's usage log (telemetry=local or full; full adds its fault lines), transcript tool calls, skill loads, doc reads, swarm commands.
    First-seen: the earliest inventory snapshot listing it (one saved per run in the state folder). Also trims the
    log to 180 days."""
    window(days)
    inv = inventory()
    own = os.path.join(ROOT or "", ".claude", "skills")  # --project ROOT's own skills: is a promoted one used?
    # shortcut: first_seen is by name, so two projects' skills of one name share it; key it by root if that misleads.
    inv |= {("project-skill", d) for d in (os.listdir(own) if ROOT and os.path.isdir(own) else [])
            if os.path.isfile(f"{own}/{d}/SKILL.md")}
    snaps = os.path.join(STATE, "inventory")
    os.makedirs(snaps, exist_ok=True)
    today = time.strftime("%Y-%m-%d", time.gmtime())  # the real date even with --until: it's what exists now
    snap = os.path.join(snaps, f"{today}.json")
    try:  # keep today's earlier runs' project skills: another project's run, or plugin scope, has none of them
        kept = {tuple(x) for x in json.load(open(snap)) if x[0] == "project-skill"}
    except Exception:
        kept = set()
    with open(snap, "w") as fh:
        json.dump(sorted(map(list, inv | kept)), fh)
    first, table = {}, swarm_map()
    was = {o: k for k, o in table.items() if o}
    for f in sorted(glob.glob(f"{snaps}/*.json")):
        try:
            for k, n in json.load(open(f)):
                n = was.get(n, n) if k == "flag" else n  # a snapshot from before swarm lists session-status's flags
                first.setdefault((k, n), os.path.basename(f)[:10])
        except Exception:
            continue
    count = dict.fromkeys(inv, 0)
    log = os.path.join(STATE, "usage.jsonl")
    on = False  # presses are judged only when the log starts by the window's start (telemetry on all window)
    if os.path.exists(log):
        rows = [(l, o) for l, o in lines(log) if isinstance(o, dict) and isinstance(o.get("t"), (int, float))]
        on = any(o["t"] <= CUT for _, o in rows)
        keep = [l for l, o in rows if o["t"] >= time.time() - 180 * 86400]
        if len(keep) < len(rows) or len(rows) < sum(1 for _ in open(log, errors="replace")):
            # ponytail: a press appended between the read and the replace is lost; a lock if that ever matters.
            with open(log + ".tmp", "w") as fh:
                fh.writelines(keep)
            os.replace(log + ".tmp", log)
        for _, o in rows:
            h = (o.get("k"), o.get("what"))
            if h[0] in FAULTS:  # one row per fault and where: a hook line, a --flag, an exit code
                n = None if h == ("wake", "wake") else o.get("n")  # a wake's n is the lines it reported, not a kind
                at = o.get("at") or ""
                if h in (("error", "session-status"), ("error", "swarm")):  # its exit line moves nearly every release: one row per command
                    at = re.sub(r":\d+$", "", at)
                at = f"{at}@{o['v']}" if ":" in at and o.get("v") else at  # a file:line holds for its version; a --flag across them
                h = (h[0], " ".join(str(x) for x in (h[1], at, n) if x not in (None, "")))
            if CUT <= o["t"] <= END:
                if h in count or h[0] in ("path", "auto", *FAULTS):
                    count[h] = count.get(h, 0) + 1
    # The pane runs these itself (no transcript shows it): their presses are measured instead, never flagged here.
    reg = open(f"{PLUGIN}/hooks/register.tsx", errors="replace").read()
    pane = {("flag", k) for k in table if ", ".join(f"'{w}'" for w in k.split()) in reg}
    # the plugin's docs only, not a project's namesakes nor the state folder's files (pending.md)
    docs = re.compile(r"(?<!/state)/session-orchestration/\S*?([\w.-]+\.md)\b")
    for f in transcripts():
        for _, o in lines(f):
            if out_of(o.get("timestamp", "")):
                continue
            c = (o.get("message") or {}).get("content")
            if o.get("type") == "user" and isinstance(c, str):  # a skill started by its slash command
                for p, s in re.findall(r"<command-name>/?([\w-]+:)?([\w-]+)</command-name>", c):
                    if not p and ("project-skill", s) in count:
                        count[("project-skill", s)] += 1
                        continue
                    s = "retro" if s == "rnd" else s  # the old name of the skill counts as retro
                    if ("skill", s) in count:
                        count[("skill", s)] += 1
            if o.get("type") != "assistant":
                continue
            for b in c or []:
                if not isinstance(b, dict) or b.get("type") != "tool_use":
                    continue
                name, inp = b.get("name", ""), b.get("input") or {}
                hit = []
                if name.startswith("mcp__session-orchestration__"):
                    hit = [("tool", name.split("__")[-1])]
                elif name == "Skill" and ("project-skill", inp.get("skill")) in count:  # no plugin: prefix
                    hit = [("project-skill", inp["skill"])]
                elif name == "Skill":
                    hit = [("skill", {"rnd": "retro"}.get(sk := str(inp.get("skill", "")).split(":")[-1], sk))]
                elif name == "Read":
                    hit = [("doc", d) for d in docs.findall(str(inp.get("file_path", "")))]
                elif name == "Bash":
                    cmd = str(inp.get("command", ""))
                    hit = [("doc", d) for d in docs.findall(cmd)]  # cat/sed of a doc
                    hit += [("flag", k) for k in swarm_uses(cmd, table)]
                for h in hit:
                    if h in count:
                        count[h] += 1
    print("kind\tfeature\tuses\tfirst_seen\tflag")
    start = time.strftime("%Y-%m-%d", time.gmtime(CUT))
    # ponytail: config keys have no use count (they're set in files, not called): listed, never flagged; count the
    # roots that set each one if a key's removal comes up. Presses count only with the log; path lines aren't inventoried.
    for k, n in sorted(count):
        known = k not in ("config", "path", "auto", *FAULTS) and (k != "press" or on)
        unused = known and (k, n) not in pane and count[(k, n)] == 0 and first.get((k, n), today) <= start
        logged = k in ("path", "auto", *FAULTS)
        print(f"{k}\t{n}\t{count[(k, n)] if known or logged else '-'}\t{first.get((k, n), '-' if logged else today)}\t{'unused' if unused else ''}")


MASKS = [(re.compile(p, re.I), r) for p, r in [
    (r"[\w.+-]+@[\w-]+(\.[\w-]+)+", "<email>"),
    (r"\b(bearer|basic)\s+(?=[\w.~+/-]*[\d+/])[\w.~+/-]{12,}=*", r"\1 <masked>"),
    (r"\b((?:\w*[_-])?(?:password|passwd|secret|token|api[_-]?key|auth[_-]?token|cookie|session[_-]?key))\b(\"?\s*[:=]\s*)(\"[^\"]*\"|'[^']*'|[^\s,;]+)", r"\1\2<masked>"),
    (r"\b(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|sk-|AKIA|AIza|eyJ)[\w.+/=-]{8,}", "<masked>"),
    (r"(?<![\w+=])(?=[\w+=]*\d)(?=[\w+=]*[A-Za-z])[\w+=]{32,}", "<masked>"),  # long opaque runs: keys, SHAs
]]
# A mixed-case run with digits and a 16+ piece between / or -: a key such as AWS's, not a path or slug.
KEYISH = re.compile(r"(?<![\w+/=.-])[\w+/=-]{24,}")
iskey = lambda m: bool(re.search(r"\d", m) and re.search(r"[a-z]", m) and re.search(r"[A-Z]", m)) and \
    max(map(len, re.split(r"[/-]", m))) >= 16


def mask(s):
    """S with emails, credentials and long opaque strings replaced, and the home folder as ~."""
    s = re.sub(re.escape(HOME) + r"(?![\w.-])", "~", s)
    for rx, r in MASKS:
        s = rx.sub(r, s)
    return KEYISH.sub(lambda m: "<masked>" if iskey(m.group(0)) else m.group(0), s)


def search(text="", days=7):
    """One line per hit of TEXT (case-insensitive, whitespace-insensitive) in sessions' prompts, messages from other
    sessions and their own text, newest first: `NAME (ID8) · DATE · who: snippet` (who: you, msg, claude; local
    time), the snippet masked and clipped like events'; masked text isn't found. Not tool calls or results, sidechains
    or the calling session. At most 3 hits a session and 30 lines, then how many more; exit 1 with no hit."""
    needle = " ".join(text.split()).lower()
    if not needle:
        sys.exit("usage: retro.py search TEXT [days=7]")
    window(days)
    longest = max(needle.replace("~", " ").split() or [""], key=len)   # ~ is the masked home: the raw line has the path
    pre = "" if re.search(r'["\\]', longest) else longest   # raw-line prefilter where JSON keeps the text as is
    me = os.environ.get("CLAUDE_CODE_SESSION_ID", "")
    hits, names = {}, {}  # session id -> [(ts, who, snippet)] over all its transcripts; its name
    for f in transcripts():
        sid = os.path.basename(f).removesuffix(".jsonl")
        if me and sid == me:
            continue
        for line in open(f, errors="replace"):
            if '"agent-name"' in line:
                try:
                    names[sid] = json.loads(line).get("agentName") or names.get(sid, "")
                except Exception:
                    pass
                continue
            if pre and pre not in line.lower():
                continue
            try:
                o = json.loads(line)
            except Exception:
                continue
            ts = o.get("timestamp", "")
            if out_of(ts) or o.get("isSidechain") or o.get("type") not in ("user", "assistant"):
                continue
            c = (o.get("message") or {}).get("content")
            txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in c or [] if isinstance(b, dict) and b.get("type") == "text")
            who = "claude" if o["type"] == "assistant" else {"human": "you", "xmsg": "msg"}.get(said(o, txt))
            t = " ".join(txt.split())
            if not who or needle not in t.lower().replace(HOME.lower(), "~"):   # cheap check before masking
                continue
            t = mask(t)
            i = t.lower().find(needle)
            if i >= 0:
                hits.setdefault(sid, []).append((ts, who, ("…" if i > 80 else "") + clip(t[max(0, i - 80):])))
    rows = sorted(((ts, sid, who, snip) for sid, g in hits.items() for ts, who, snip in g), reverse=True)
    shown, per, cut = [], {}, set()
    when = lambda ts: P(ts).astimezone().strftime("%Y-%m-%d %H:%M") if ts else "-"
    for ts, sid, who, snip in rows:
        if per.get(sid, 0) < 3 and len(shown) < 30:
            per[sid] = per.get(sid, 0) + 1
            nm = names.get(sid)
            shown.append(f"{nm + ' (' + sid[:8] + ')' if nm else sid[:8]} · {when(ts)} · {who}: {snip}")
        else:
            cut.add(sid)
    print("\n".join(shown) or f"no hits for {text!r} in {days} days")
    if cut:
        print(f"… {len(rows) - len(shown)} more (sessions: {len(cut)}): narrow TEXT or days, or --peek ID")
    if not shown:
        sys.exit(1)


def tsv(d, name):
    """DIR/NAME's rows as dicts (tab-separated, no quoting); [] when the file is missing."""
    csv.field_size_limit(10**9)
    try:
        with open(os.path.join(d, name), errors="replace", newline="") as f:
            return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))
    except FileNotFoundError:
        return []


med = lambda xs: statistics.median(xs) if xs else 0
ep = lambda s: calendar.timegm(time.strptime(s[:16], "%Y-%m-%dT%H:%M")) + (int(s[17:19]) if s[17:19].isdigit() else 0)
UTC = lambda s: datetime.fromisoformat(s.replace("Z", "")[:19]).replace(tzinfo=timezone.utc)
LAND = re.compile(r"gh pr (merge|view|checks)|gh run (watch|list|view)|session-status --land|(?<![\w.-])swarm land\b")


def deny_class(d2):
    """An events.tsv deny row's class, from its detail2 (`source/reasonType: message`)."""
    src, _, msg = d2.partition(": ")
    if msg.startswith("Background session: this compound command"):
        return "split-hint"
    if "gave no verdict" in msg or "Classifier unavailable" in msg:
        return "no-verdict"
    if src.startswith("hook"):
        return "hook-block"
    return "refusal" if "classifier" in src else "other:" + src[:30]


def wait_class(r):
    """A waits.tsv row's class: what the call waited on."""
    c, tool = r.get("input") or "", r.get("tool") or ""
    if re.search(r"gh pr checks|gh run watch|--watch", c):
        return "ci-watch"
    if re.search(r"\.test\.sh|plugin test|tsc ", c):
        return "tests"
    if tool in ("Edit", "Write", "NotebookEdit"):
        return "edit"
    if tool in ("AskUserQuestion", "ExitPlanMode") or "ask_approval" in tool:
        return "ask"
    if tool != "Bash":
        return "tool:" + tool[:28]
    return "cd…" if c.startswith("cd ") else "bash-other"


def usage_faults(d):
    return [u for u in tsv(d, "usage.tsv") if u.get("kind") in FAULTS or (u.get("feature") or "").startswith(("fold-", "unfold-", "card-"))]


RELAY = re.compile(r"^relay (verified|rejected): (.*)$", re.M)


def strip_action(s):
    """s without its trailing ` (ACTION)`, however deep ACTION's own parentheses nest."""
    if not s.endswith(")"):
        return s
    depth = 0
    for i in range(len(s) - 1, -1, -1):
        depth += {")": 1, "(": -1}.get(s[i], 0)
        if depth == 0:
            return s[:i].rstrip() if i and s[i - 1] == " " else s
    return s


def relays():
    """Relayed approvals the hook checked (context-watch's `relay verified: …` / `relay rejected: REASON (ACTION)`
    lines in a session's hook context), in the window: totals, rejections by reason, and per session."""
    per, why, done = collections.defaultdict(collections.Counter), collections.Counter(), set()
    for f in transcripts():
        sid, mine = os.path.basename(f)[:8], set()
        for line in open(f, errors="replace"):
            if "relay verified: " not in line and "relay rejected: " not in line:
                continue   # parse only the few lines that can hold a verdict
            try:
                o = json.loads(line)
            except ValueError:
                continue
            a = o.get("attachment")
            if copied(o, done, mine) or not isinstance(a, dict) or a.get("type") != "hook_additional_context" or out_of(o.get("timestamp") or ""):
                continue
            c = a.get("content")
            for v, rest in RELAY.findall("\n".join(c) if isinstance(c, list) else str(c or "")):
                per[sid][v] += 1
                if v == "rejected":   # the reason, its ACTION and the key or name it names left out
                    why[strip_action(rest).split(" names ")[0][:60]] += 1
        done |= mine
    tot = sum(per.values(), collections.Counter())
    print(f"relays verified {tot['verified']} rejected {tot['rejected']} sessions {len(per)} "
          f"(with a rejection: {sum(bool(c['rejected']) for c in per.values())})")
    print("relay rejections by reason:", why.most_common(8))
    print("relays per session (verified/rejected):",
          " ".join(f"{s}:{c['verified']}/{c['rejected']}" for s, c in sorted(per.items(), key=lambda x: -x[1]["rejected"])[:15]))


# ---------- injections: the "read DOC when EVENT" pointers doc-inject.sh and approved-action.sh's posting_rules now
# cover, judged per context (from the session start or a compact_boundary to the next), before vs after their install.
INJ_SPLIT = "2026-12-11T19:15"   # 0.304.0 installed here: doc-inject.sh and posting_rules from then on
I_SINCE = {"relaying.md": "2026-11-29T10:15"}   # a doc judged only in sessions started once it existed (93b8e049)
INJ_HEAD = re.compile(r"^(?:From \S*/)?([\w-]+\.md)\b[^\n]*sent once per context")   # doc-inject.sh's header line
INJ_POST = "The rules for these commands (worker.md, sent once per context):"   # posting_rules' marker in a denial
I_HEREDOC = re.compile(r"<<-?\s*['\"]?(\w+)['\"]?[^\n]*\n.*?\n\s*\1[ \t]*(?=\n|$)", re.S)
I_MENTION = re.compile(r"^(grep|rg|jq|python3?|sed|cat|git log|echo|printf|awk|head|tail|wc)\b")
I_READ = re.compile(r"^(cat|head|tail|sed -n|rtk read|less|bat)\b")
I_READONLY = re.compile(r"^(cat|head|tail|sed -n|less|grep|rg|ls|wc|find|jq|stat|file|rtk (read|grep|ls|find|git (log|show|diff|status))|"
                        r"git (-C \S+ )?(log|show|diff|status|branch|rev-parse|merge-base|ls-files)|cd|pwd|echo|printf|date|which|type)\b")
I_PANE = re.compile(r"^Coordinator pane( action for | reply for the session |: the user (ran the command session |pressed Run on the "   # doc-inject.sh's
                    r"command session |pressed a project action,|cancelled the stale ask |wants to talk about the ask ))", re.M)
I_RELAY = re.compile(r"(^|\n)APPROVAL relayed from the user\nQuote:")
I_DENY = re.compile(r"PreToolUse:\w+ hook error|denied|[Pp]ermission to use")
I_SLOW = re.compile(r"timed out; blocking because onFailure")   # a hook that ran out of time, not a verdict
I_POST = re.compile(r"gh\s+((pr|issue)\s+comment\b|.*--body-file\b|api\s.*comments.*(-f|-F|--field|--raw-field)\s+body)")


def text_of(c):
    """A message content's text: its text blocks and tool results' text, joined."""
    if isinstance(c, str):
        return c
    return "\n".join(b.get("text", "") if b.get("type") == "text" else text_of(b.get("content")) if b.get("type") == "tool_result" else ""
                     for b in c or [] if isinstance(b, dict))


def i_segs(cmd):
    """A Bash command's simple commands: heredoc bodies, leading assignments and wrappers (rtk proxy, exec…) dropped."""
    out = []
    for s in re.split(r"&&|\|\||;|\||\n", I_HEREDOC.sub("\n", cmd or "")):
        s = re.sub(r"^(rtk proxy|command|exec|time|nohup)\s+", "", re.sub(r"^(\w+=\S*\s+)+", "", s.strip().lstrip("({ ").strip()))
        if s:
            out.append(s)
    return out


def i_bash(e, test):
    """e is a Bash call one of whose commands (not one that only mentions it: grep, echo…) passes test."""
    return e[0] == "tool" and e[1] == "Bash" and any(test(s) for s in i_segs(e[2].get("command", "")) if not I_MENTION.match(s))


def i_reads(e, doc):
    k, a, b = e[:3]
    if k == "file":
        return a.endswith("/" + doc)
    if k == "tool" and a == "Read":
        return str(b.get("file_path", "")).endswith("/" + doc)
    return k == "tool" and a == "Bash" and any(I_READ.match(s) and re.search(r"(^|[/\s'\"])" + re.escape(doc) + r"\b", s)
                                               for s in i_segs(b.get("command", "")))


def i_action(e):
    """A tool call that acts (not a read, a search or a read-only Bash command)."""
    if e[0] != "tool" or e[1] in ("Read", "Grep", "Glob", "LS", "ToolSearch", "Skill", "TaskGet", "TaskList", "TaskOutput", "advisor"):
        return False
    ss = i_segs(e[2].get("command", "")) if e[1] == "Bash" else []
    return e[1] != "Bash" or not (ss and all(I_READONLY.match(s) for s in ss))


def i_body(s):
    s = re.sub(r"^(Another Claude session sent a message:|The session-orchestration plugin sent a message:)\s*", "", s)
    return re.sub(r"^<cross-session-message[^>]*>\s*", "", s)


def i_ss(e, flag):
    w = lambda s: (s.split() or [""])[0]
    return i_bash(e, lambda s: (w(s) == "session-status" or w(s).endswith("/session-status")) and re.search(r"\s" + flag + r"\b", s))


i_merge = lambda e: i_bash(e, lambda s: re.match(r"gh\s+pr\s+merge\b", s))
i_post = lambda e: i_bash(e, lambda s: I_POST.match(s))
I_GATED = re.compile(r"gh\s+pr\s+(merge|review)\b|gh\s+(pr|issue)\s+(comment|create)\b|gh\s+api\s.*(comments|reviews)|(\S*/)?(session-status\s.*--|swarm\s+)land\b|"
                     r"(bitbucketdc-cli|forgejo-cli)\s+pr\s+(comment\s+(create|update)|create)\b|jiradc-cli\s+issue\s+comment\s+(create|update)\b|msgraph\s+(message|mail)\s")
i_gated = lambda e: i_bash(e, lambda s: I_GATED.match(s)) or i_post(e)   # posting_rules' reach: a merge, a post or a send
i_pane = lambda e: e[0] == "prompt" and I_PANE.search(e[1]) is not None   # doc-inject.sh greps each line of the prompt
i_answer = lambda e: e[0] == "prompt" and re.search(r"^Approval pane answer for ", e[1], re.M) is not None
i_relay_in = lambda e: (e[0] == "prompt" or (e[0] == "tres" and not re.search(r"session-status|\bswarm\b", e[2]))) \
    and "<cross-session-message" in e[1] and I_RELAY.search(e[1]) is not None
i_midturn = lambda e: e[0] == "tres" or e[2] == "queued"
i_msg = lambda e: e[0] == "tool" and (e[1] == "SendMessage" or e[1].endswith("__reply"))

# (kind, situation, doc, trigger, mode): mode before = read before the trigger (or injected by the trigger's own
# result); after = read or injected by the first action after it (or the next prompt, when the turn acts on none).
I_SITS = [
    ("coord", "pane.md after a Coordinator pane prompt", "pane.md", i_pane, "after"),
    ("coord", "relaying.md after an Approval pane answer prompt", "relaying.md", i_answer, "after"),
    ("coord", "relaying.md before the first --relay", "relaying.md", lambda e: i_ss(e, "--relay") or i_bash(e, lambda s: re.match(r"(\S*/)?swarm\s+approval\s+relay\b", s)), "before"),
    ("task", "worker.md after a relay block arrives", "worker.md#approvals", i_relay_in, "after"),
    ("task", "worker.md before gh pr merge", "worker.md#posting", i_merge, "before"),
    ("task", "worker.md before a gh comment / --body-file post", "worker.md#posting", i_post, "before"),
    ("task", "worker.md at the first denied gated call", "worker.md#posting", lambda e: e[0] == "tres" and e[4][1] and e[4][2], "before"),
]
# Each doc's gate: the situation its coverage is read from, and its outcome metric (a bad outcome's share).
I_GATE = {"posting": ("worker.md at the first denied gated call", "repeat deny"),
          "relaying": ("relaying.md after an Approval pane answer prompt", "relay rejected (worker hook)"),
          "pane": ("pane.md after a Coordinator pane prompt", "pressed again in 15 min or a hook denial"),
          "relay": ("worker.md after a relay block arrives [prompt]", "first action failed or approval re-asked")}


def i_load(f, until):
    """A main-thread transcript as (name, first prompt, start, contexts); each context a list of events (kind, a, b, ts, x):
    prompt (text, source), hook (text, event), inj (doc, bytes), file (name), tool (name, input, id: x),
    tres (text, the call's input as JSON, x = (id, errored, a denied merge or post, one the approval hook timed out on)). Lines after until are left out."""
    ctxs, cur, name, first, start, tools = [], [], "", None, None, {}
    for _, d in lines(f):
        ts = d.get("timestamp") or ""
        if not isinstance(d, dict) or d.get("isSidechain") or ts[:16] >= until:
            continue
        start = start or ts[:16] or None
        t = d.get("type")
        if t in ("custom-title", "agent-name"):
            name = d.get("customTitle") or d.get("agentName") or name
        elif t == "system" and d.get("subtype") == "compact_boundary":
            ctxs.append(cur)
            cur = []
        elif t == "user":
            c = (d.get("message") or {}).get("content")
            res = [b for b in c if isinstance(b, dict) and b.get("type") == "tool_result"] if isinstance(c, list) else []
            for b in res:
                s, call = text_of(b.get("content")), tools.get(b.get("tool_use_id"))
                err = bool(b.get("is_error"))
                gated = bool(call) and i_gated(call) and err and I_DENY.search(s) is not None
                slow = gated and I_SLOW.search(s) is not None   # it sent no rules and the call broke none
                cur.append(("tres", s, json.dumps(call[2])[:600] if call else "", ts, (b.get("tool_use_id"), err, gated and not slow, slow)))
                if err and INJ_POST in s and re.match(r"PreToolUse:\w+ hook error", s):   # not a grep or diff quoting it
                    cur.append(("inj", "worker.md#posting", len(s[s.index(INJ_POST):].encode()), ts, None))
            s = "" if res else text_of(c)
            if s.strip():
                src = str((d.get("origin") or {}).get("kind") or "none")
                if first is None and src in ("human", "none") and not re.match(r"<|Base directory for this skill|Stop hook|\[|This session is being continued", s):
                    first = s
                cur.append(("prompt", s, src, ts, None))
        elif t == "attachment":
            a = d.get("attachment") or {}
            if a.get("type") == "queued_command":
                p = a.get("prompt")
                cur.append(("prompt", p if isinstance(p, str) else text_of(p), "queued", ts, None))
            elif a.get("type") == "hook_additional_context":
                c = a.get("content")
                for s in c if isinstance(c, list) else [str(c)]:
                    s = str(s)
                    cur.append(("hook", s, str(a.get("hookEvent")), ts, None))
                    m = INJ_HEAD.match(s)
                    if m:   # worker.md's is its approvals rules (its posting rules come in a denial, INJ_POST)
                        doc = m.group(1) + ("#approvals" if m.group(1) == "worker.md" and "rules for a relayed approval" in m.group(0) else "")
                        cur.append(("inj", doc, len(s.encode()), ts, None))
            elif a.get("type") == "file":
                cur.append(("file", str(a.get("filename") or ""), "", ts, None))
        elif t == "assistant":
            for b in (d.get("message") or {}).get("content") or []:
                if isinstance(b, dict) and b.get("type") == "tool_use":
                    e = ("tool", b.get("name") or "", b.get("input") or {}, ts, b.get("id"))
                    cur.append(e)
                    tools[b.get("id")] = e
    ctxs.append(cur)
    return name, first or "", start or "", ctxs


def i_turn_end(ctx, i):
    """The index of the first action after i, or of the next prompt when the turn acts on none."""
    j = i + 1
    while j < len(ctx) and not i_action(ctx[j]) and not (ctx[j][0] == "prompt" and ctx[j][2] in ("human", "peer", "plugin", "queued")):
        j += 1
    return j


def i_judge(ctx, i, doc, mode):
    """(read, covered) for the trigger at i. doc may name a section (worker.md#posting): a read of the file counts,
    an injection only of that section."""
    has = lambda upto, inj: any(i_reads(e, doc.split("#")[0]) or (inj and e[0] == "inj" and e[1] == doc) for e in ctx[:upto])
    if mode == "after":
        j = i_turn_end(ctx, i)
        return has(j, False), has(j, True)
    k = i + 1   # before: the trigger call's own result (posting_rules arrives with its denial) counts as covering
    if ctx[i][0] == "tool":
        k = next((n + 1 for n in range(i, len(ctx)) if ctx[n][0] == "tres" and ctx[n][4][0] == ctx[i][4]), i)
    while 0 < k < len(ctx) and ctx[k][0] == "inj" and ctx[k - 1][0] in ("tres", "inj"):
        k += 1
    return has(i, False), has(k, True)


def i_epoch(ts):
    return calendar.timegm(time.strptime(ts[:16], "%Y-%m-%dT%H:%M")) if ts else 0


def i_outcomes(kind, ctx):
    """This context's outcomes: {metric: (n, bad, (read, covered))}: the doc read, and read or injected, at the event."""
    out = {}
    if kind == "task":
        den = [n for n, e in enumerate(ctx) if e[0] == "tres" and e[4][2]]
        if den:   # posting: another merge or post denied after the first one
            out["repeat deny"] = (1, len(den) > 1, i_judge(ctx, den[0], "worker.md#posting", "before"))
        posts = [e for e in ctx if i_post(e)]
        if posts:   # posting: every post's body from --body-file <absolute path>
            out["post from --body-file /abs"] = (len(posts), sum(not re.search(r"--body-file[ =]['\"]?/", e[2].get("command", "")) for e in posts),
                                                 i_judge(ctx, ctx.index(posts[0]), "worker.md#posting", "before"))
        r = next((n for n, e in enumerate(ctx) if i_relay_in(e) and not i_midturn(e)), None)
        if r is not None:   # relay: the first action after it failed, or the session asked for an approval again
            j = i_turn_end(ctx, r)
            failed = j < len(ctx) and ctx[j][0] == "tool" and any(e[0] == "tres" and e[4][0] == ctx[j][4] and e[4][1] for e in ctx[j:])
            reask = any(i_msg(e) and "approv" in json.dumps(e[2]).lower() and "?" in json.dumps(e[2]) for e in ctx[r:])
            out["first action failed or approval re-asked"] = (1, failed or reask, i_judge(ctx, r, "worker.md#approvals", "after"))
        return out
    a = next((n for n, e in enumerate(ctx) if i_answer(e)), None)
    if a is not None:   # relaying: a relay block written by hand (the worker's hook rejections: injections' main loop)
        hand = any(e[0] == "tool" and e[1] != "Bash" and "APPROVAL relayed from the user" in json.dumps(e[2]) for e in ctx[a:])
        out["relay written by hand"] = (1, hand, i_judge(ctx, a, "relaying.md", "after"))
    p = next((n for n, e in enumerate(ctx) if i_pane(e)), None)
    if p is not None:   # pane: a prompt pressed again within 15 min (not acted on), or a hook denial in its turn
        seen, again = {}, False
        for e in ctx[p:]:
            if i_pane(e):
                b, t = i_body(e[1]).strip(), i_epoch(e[3])
                again |= b in seen and t - seen[b] <= 900
                seen[b] = t
        end = next((n for n in range(p + 1, len(ctx)) if ctx[n][0] == "prompt" and ctx[n][2] in ("human", "peer", "plugin")), len(ctx))
        denied = any(e[0] == "tres" and e[4][1] and "hook error" in e[1] for e in ctx[p:end])
        out["pressed again in 15 min or a hook denial"] = (1, again or denied, i_judge(ctx, p, "pane.md", "after"))
    return out


def injections(*args):
    """Coverage and outcome of the docs doc-inject.sh and posting_rules send, before vs after their install (INJ_SPLIT).
    Cohorts by session start: before = [--since, split), after = [split, --until). Prints TSV: `coverage` rows per
    situation (arose, read, covered = read or injected, coverage), `outcome` rows per metric and group (covered at the
    event or not; all, for a metric unlinkable to the read), `bytes` rows per doc (injected bytes, sessions, bytes per
    session of the cohort), and a `gate` row per doc: after-cohort coverage and n, its outcome against the before
    cohort's read group (its all group, if it has one), and the verdict
    (wait: under 7 days or n < 30; fail: coverage < 93% or the outcome worse by over 5 points and significantly)."""
    global CUT, CUT_ISO, END_ISO
    o = dict(zip(args[::2], args[1::2]))
    if len(args) % 2 or set(o) - {"--since", "--until"}:
        sys.exit("usage: retro.py injections [--since YYYY-MM-DD[THH:MM]] [--until YYYY-MM-DD[THH:MM]]")
    until = o.get("--until", time.strftime("%Y-%m-%dT%H:%M", time.gmtime(END)))[:16]
    since = o.get("--since", time.strftime("%Y-%m-%dT%H:%M", time.gmtime(i_epoch(INJ_SPLIT) - 28 * 86400)))[:16]
    since, until = (s if "T" in s else s + "T00:00" for s in (since, until))
    CUT, CUT_ISO, END_ISO = i_epoch(since), since, until
    cov = collections.defaultdict(lambda: [0, 0, 0])   # (cohort, situation) -> arose, read, covered
    oc = collections.defaultdict(lambda: [0, 0])   # (cohort, metric, group) -> n, bad
    inj = collections.defaultdict(lambda: [0, 0, set()])   # (cohort, doc) -> injections, bytes, sessions
    nses = collections.Counter()
    for f in transcripts():
        if "probe" in os.path.basename(os.path.dirname(f)) or headless(f):
            continue
        name, first, start, ctxs = i_load(f, until)
        if not start or start < since:
            continue
        coh = "after" if start >= INJ_SPLIT else "before"
        kind = "coord" if re.match(r'Act as a coordinator|You succeed "|Coordinate \S+:', first) or re.search(r"-coordinator(-prev-\d+|-next)?$", name) else "task"
        nses[coh] += 1
        for ctx in ctxs:
            for k, label, doc, trig, mode in I_SITS:
                i = next((n for n, e in enumerate(ctx) if trig(e)), None) if k == kind and start >= I_SINCE.get(doc, "") else None
                if i is None:
                    continue
                read, covered = i_judge(ctx, i, doc, mode)
                for lb in (label, label + (" [mid-turn]" if i_midturn(ctx[i]) else " [prompt]")) if trig is i_relay_in else (label,):
                    c = cov[(coh, lb)]
                    c[0] += 1; c[1] += read; c[2] += covered
            for m, (n, bad, (read, covered)) in i_outcomes(kind, ctx).items():
                if m == "relay written by hand" and start < I_SINCE["relaying.md"]:
                    continue
                # the before cohort's group is its read group (a session started before the split may get an injection)
                c = oc[(coh, m, "covered" if (covered if coh == "after" else read) else "not")]
                c[0] += n; c[1] += bad
            for e in ctx:
                if e[0] == "inj":
                    c = inj[(coh, e[1])]
                    c[0] += 1; c[1] += e[2]; c[2].add(f)
                elif e[0] == "tres" and (e[4][2] or e[4][3]):
                    c = oc[(coh, "gated call blocked by a hook timeout", "all")]
                    c[0] += 1; c[1] += e[4][3]
                elif e[0] == "hook" and e[3][:16] >= I_SINCE["relaying.md"]:
                    # relaying: context-watch.sh writes the verdict in the worker's transcript, unlinkable to the
                    # coordinator's read, so it is counted per cohort (by the verdict's time) as a whole
                    for v, _ in RELAY.findall(e[1]):
                        c = oc[("after" if e[3][:16] >= INJ_SPLIT else "before", "relay rejected (worker hook)", "all")]
                        c[0] += 1; c[1] += v == "rejected"
    pct = lambda a, b: f"{a / b:.0%}" if b else "-"
    days = (min(i_epoch(until), time.time()) - i_epoch(INJ_SPLIT)) / 86400
    print(f"injections since {since} until {until} split {INJ_SPLIT}: sessions before {nses['before']} after {nses['after']}, "
          f"after-cohort days {max(days, 0):.1f}")
    print("coverage\tcohort\tsituation\tarose\tread\tcovered\tread_rate\tcoverage")
    for (coh, lb), (a, r, c) in sorted(cov.items(), key=lambda x: (x[0][1], x[0][0] != "before")):
        print(f"coverage\t{coh}\t{lb}\t{a}\t{r}\t{c}\t{pct(r, a)}\t{pct(c, a)}")
    print("outcome\tcohort\tmetric\tgroup\tn\tbad\tbad_rate")
    for (coh, m, g), (n, bad) in sorted(oc.items(), key=lambda x: (x[0][1], x[0][0] != "before", x[0][2])):
        print(f"outcome\t{coh}\t{m}\t{g}\t{n}\t{bad}\t{pct(bad, n)}")
    print("bytes\tcohort\tdoc\tinjections\tbytes\tsessions\tbytes_per_session")
    for (coh, doc), (n, b, s) in sorted(inj.items()):
        print(f"bytes\t{coh}\t{doc}\t{n}\t{b}\t{len(s)}\t{b // max(nses[coh], 1)}")
    print("gate\tdoc\tcoverage\tn\tbad_after\tbad_before_read\tverdict")
    for doc, (sit, m) in I_GATE.items():
        a, _, c = cov[("after", sit)]
        an = sum(oc[("after", m, g)][0] for g in ("covered", "not", "all"))
        ab = sum(oc[("after", m, g)][1] for g in ("covered", "not", "all"))
        bn, bb = oc[("before", m, "all" if ("before", m, "all") in oc else "covered")]
        print(f"gate\t{doc}\t{pct(c, a)}\t{min(a, an)}\t{pct(ab, an)}\t{pct(bb, bn)}\t{i_verdict(days, a, c, an, ab, bn, bb)}")


def i_verdict(days, a, c, an, ab, bn, bb):
    """A doc's gate (docs-cleanup plan section 2): after-cohort coverage c of a contexts, its outcome ab bad of an, against
    the before cohort's read group, bb bad of bn. Wait under 7 days or n < 30; fail on coverage < 93%, or an outcome worse
    by over 5 points and significantly (two-proportion z >= 1.96)."""
    if days < 7 or min(a, an) < 30:
        return "wait"
    if not bn:
        return "wait: no baseline"
    if c < 0.93 * a:
        return "fail: coverage"
    pa, pb = ab / an, (bb / bn if bn else 0)
    pool = (ab + bb) / (an + bn)
    z = (pa - pb) / (pool * (1 - pool) * (1 / an + 1 / bn)) ** 0.5 if bn and 0 < pool < 1 else 0
    return "fail: outcome" if pa - pb > 0.05 and z >= 1.96 else "pass (check no new feedback case)"


EDITS = ("Edit", "Write", "NotebookEdit", "MultiEdit")


def edit_waste():
    """Two waste counts from the window's transcripts: edits refused because the file wasn't read yet (with the Read of
    that file and the repeated edit after each, the calls the refusal cost), and sessions that ran
    `swarm session handover --self` before any Edit or Write (their tokens and USD)."""
    unread, follow, idle, done = 0, 0, [], set()   # idle: (session, tokens, usd) handed over before their first edit
    for f in transcripts():
        sid, best, calls, owed, mine = os.path.basename(f)[:8], {}, {}, {}, set()   # owed: path -> calls still due after a refusal
        edited = handed = False
        for _, o in lines(f):
            m = o.get("message")
            if not isinstance(m, dict) or copied(o, done, mine):
                continue
            inwin = not out_of(o.get("timestamp") or "")   # state runs over the whole session; only the counts keep to the window
            c = m.get("content")
            if o.get("type") == "assistant":
                rid, u = o.get("requestId") or m.get("id"), m.get("usage") or {}
                if inwin and rid and u and m.get("model") != "<synthetic>" and u.get("output_tokens", 0) >= best.get(rid, ({},))[0].get("output_tokens", -1):
                    best[rid] = (u, m.get("model"))   # a request's lines repeat its usage as it streams: the most output is the final one
                for b in c if isinstance(c, list) else []:
                    if not isinstance(b, dict) or b.get("type") != "tool_use":
                        continue
                    name, inp = b.get("name"), b.get("input") if isinstance(b.get("input"), dict) else {}
                    path = inp.get("file_path") or inp.get("notebook_path")
                    calls[b.get("id")] = (name, path)
                    if path in owed and (name == "Read") == (owed[path] == 2):   # first its Read, then the edit again
                        follow += inwin
                        owed[path] -= 1
                        if not owed[path]:
                            del owed[path]
                    if name in EDITS:
                        edited = True
                    elif name == "Bash" and not edited and not handed:
                        cmd = str(inp.get("command") or "")
                        hm = HANDOVER.search(cmd)
                        handed = inwin and bool(hm) and hm.group(1) == "handover" and re.search(r"--self\b", cmd) is not None
            elif o.get("type") == "user":
                for b in c if isinstance(c, list) else []:
                    if not isinstance(b, dict) or b.get("type") != "tool_result" or not b.get("is_error"):
                        continue
                    name, p = calls.get(b.get("tool_use_id"), (None, None))
                    if name in EDITS and "File has not been read yet" in str(b.get("content")):   # not a Read or grep quoting it
                        unread += inwin
                        if p:
                            owed[p] = 2
        done |= mine
        for _, reqs in sub_requests(f, done):   # its subagents' requests count in its tokens and usd
            best.update({rid: (r["u"], r["model"]) for rid, r in reqs.items() if not out_of(r["ts"])})
        if handed:
            idle.append((sid, sum(sum(req_tokens(u)) for u, _ in best.values()), sum(req_usd(u, md) for u, md in best.values())))
    print(f"edits refused as unread {unread} (their Read and repeated edit: {follow} calls)")
    print(f"self-handovers before any edit {len(idle)} sessions, tokens {sum(x[1] for x in idle) / 1e6:.1f}M "
          f"usd {sum(x[2] for x in idle):.2f} (rates {RATES_ID}):", " ".join(s for s, _, _ in sorted(idle, key=lambda x: -x[1])[:15]))


def waste(d="", days=7, opening_chars=24):
    """The waste counts of a retro folder: DIR's sessions.tsv, events.tsv, waits.tsv and usage.tsv (each optional, as
    this script's commands wrote them) and the denial log, in the window. Counts and ids only."""
    if not d:
        sys.exit("usage: retro.py waste DIR [days=7]")
    window(days)
    N = int(opening_chars)
    s = tsv(d, "sessions.tsv")
    if s:
        n = lambda k: sum(float(r[k] or 0) for r in s)
        co = [r for r in s if "coordinator" in r["name"]]
        print(f"sessions {len(s)} usd {n('usd'):.2f} out {n('out_tok') / 1e6:.1f}M cw {n('cache_write') / 1e6:.1f}M "
              f"cr {n('cache_read') / 1e6:.1f}M peak_ctx median {int(med([int(r['peak_ctx']) for r in s]))} "
              f"compacted {sum(r['compacts'] not in ('', '0') for r in s)} ({int(n('compacts'))}) "
              f"coordinator-named {len(co)} usd {sum(float(r['usd']) for r in co):.2f} rates {rates_of(s)}")
    live = [r for r in tsv(d, "events.tsv") if not r.get("test")]   # headless test sessions left out
    if live:
        opening = lambda cmd: re.sub(r"\s+", " ", cmd).strip()[:N]
        by = collections.defaultdict(list)
        for r in live:
            by[r["session"]].append(r)
        den, retry, hooks = collections.Counter(), collections.Counter(), collections.Counter()
        land = 0
        for rs in by.values():
            for k, r in enumerate(rs):
                if r["kind"] != "deny":
                    continue
                c = deny_class(r["detail2"] or "")
                den[c] += 1
                if c == "hook-block":
                    hooks[re.sub(r"[0-9a-f]{8,}|\d+", "N", r["detail2"].partition(": ")[2])[:70]] += 1
                    land += bool(LAND.search(r["detail"] or ""))
                name, _, arg = (r["detail"] or "").partition(": ")
                if name != "Bash":
                    continue
                t, o, own = ep(r["ts"]), opening(arg), True
                for r2 in rs[k + 1:]:   # the same opening again within 5 minutes; the first is the denied call's own row
                    if ep(r2["ts"]) - t > 300:
                        break
                    if r2["kind"] == "bash" and opening(r2["detail"] or "") == o:
                        if own:
                            own = False
                            continue
                        retry[c] += 1
                        break
        print("deny", sum(den.values()), dict(den))
        print("retries", sum(v for k, v in retry.items() if k != "split-hint"), dict(retry))
        print("hook blocks on landing commands", land)
        print("hook block texts:")
        for k, v in hooks.most_common(12):
            print(f"  {v:4d}  {k}")
        bang = {(r["session"], r["detail"]) for r in live if r["kind"] == "bang"}
        cnt = collections.Counter(r["kind"] for r in live)
        print("bang distinct", len(bang), "sessions", len({x for x, _ in bang}),
              " ".join(f"{k} {cnt[k]}" for k in ("ran", "self", "ask", "human", "xmsg", "err")))
        print("bang openings:", collections.Counter(re.sub(r"\s+", " ", c).split(" ")[0][:30] for _, c in bang).most_common(12))
    w = tsv(d, "waits.tsv")
    if w:
        for tag in ("", "sleep"):
            byc = collections.defaultdict(lambda: [0, 0])
            for r in w:
                if (r.get("sleep") or "") == tag:
                    v = byc[wait_class(r)]
                    v[0] += 1; v[1] += int(float(r["minutes"] or 0))
            print(f"waits{' (sleep)' if tag else ''}", sum(v[0] for v in byc.values()), "minutes", sum(v[1] for v in byc.values()),
                  sorted(((k, *v) for k, v in byc.items()), key=lambda x: -x[2])[:10])
        print("waits by decision:", collections.Counter(r["decision"] for r in w).most_common(6),
              "clicked", sum(r.get("clicked") == "yes" for r in w))
    relays()
    edit_waste()
    dn, p = [], f"{HOME}/.cache/session-status/denied.jsonl"
    rset = {os.path.abspath(os.path.expanduser(ROOT)), os.path.realpath(os.path.expanduser(ROOT))} if ROOT else set()
    for _, o in lines(p) if os.path.exists(p) else []:
        if not isinstance(o, dict) or not isinstance(o.get("time"), (int, float)) or not CUT <= o["time"] <= END:
            continue
        cwd = str(o.get("cwd") or "")
        if ROOT and not any(cwd == r or cwd.startswith(r.rstrip("/") + "/") for r in rset):
            continue
        rs = str(o.get("reason") or "")
        o["k"] = ("noverdict" if "Classifier unavailable" in rs or "no verdict" in rs else
                  "split" if "Background session: this compound command" in rs else "refusal")
        dn.append(o)
    print("denied.jsonl", len(dn), dict(collections.Counter(o["k"] for o in dn)))
    print("refusal reasons:", collections.Counter(str(o.get("reason"))[:40] for o in dn if o["k"] == "refusal").most_common(8))
    f = usage_faults(d)
    if f:
        print("usage faults:", "; ".join(f"{u['kind']} {u['feature']} {u['uses']}" for u in f))


def merges(d="", prs_json="", days=7, repo="", runs_json=""):
    """The merge rows of DIR's units.tsv against the host's PR list (PRS_JSON: number, createdAt, mergedAt): how long a
    merge command took to land, and Claude $ per PR Claude work merged (a session's own command, or a reviewer on
    the host). Gemini runs' merges cost no $, so they never divide it: they get a line of their own, with the pool % and
    the Claude $ that coordinated and reviewed them. OWNER/REPO drops merge rows that name another repo and counts only
    the $ and Gemini runs started in REPO's folder (with --project: all of the project's). Then
    quality()'s rows (PRS_JSON with headRefName, reviews, title, body; RUNS_JSON the host's CI runs)."""
    if not d or not prs_json:
        sys.exit("usage: retro.py merges DIR PRS_JSON [days=7] [OWNER/REPO] [RUNS_JSON]")
    window(days)
    prs = {p["number"]: p for p in json.load(open(prs_json))}
    s = tsv(d, "sessions.tsv")
    # shortcut: a repo's sessions are those started in a folder named like it (or under one); map git remotes if a
    # repo is checked out under another name
    name = "" if PROJECT else repo.split("/")[-1]   # --project picked the sessions already, a former root's too
    here = {os.path.basename(f)[:8] for f in transcripts() if name in (first_cwd(f) or "").split("/")} if name else set()
    mine = [r for r in s if r["session"] in here]
    usd_all = sum(float(r["usd"] or 0) for r in mine or s)
    sstart = {r["session"]: r["start"] for r in s}
    num = lambda r: r["id"].rpartition("#")[2]
    ms = [r for r in tsv(d, "units.tsv") if r["kind"] == "merge" and num(r).isdigit()
          and not (repo and "#" in r["id"] and r["id"].rpartition("#")[0] != repo)]
    nums = collections.Counter(int(num(r)) for r in ms)
    mins = lambda a, b: (UTC(a) - UTC(b)).total_seconds() / 60
    p90 = lambda x: sorted(x)[min(len(x) - 1, int(0.9 * len(x)))] if x else 0
    m2m, o2m, s2m, notm, seen, gem, other = [], [], [], set(), set(), set(), set()
    for r in ms:
        n = int(num(r))
        p = prs.get(n) or {}
        if not p.get("mergedAt"):
            notm.add(n)
            continue
        if n in seen:   # a PR's first merge row only
            continue
        seen.add(n)
        o2m.append(mins(p["mergedAt"], p["createdAt"]))
        if r["session"] == "gemini":
            gem.add(n)
        if r["session"] in ("host", "gemini"):   # its ts is the merge's or the run's end, not a command's
            continue
        if mine and r["session"] not in here:   # merged by a session started elsewhere: its $ isn't in usd_all
            other.add(n)
        m2m.append(mins(p["mergedAt"], r["ts"]))
        if r["session"] in sstart:
            s2m.append(mins(r["ts"], sstart[r["session"]]))
    say = (lambda *_: None) if JSON else print
    some = lambda xs, f: round(f(xs), 2) if xs else None
    say(f"merge rows {len(ms)} distinct {len(nums)} dup {sorted(n for n, c in nums.items() if c > 1)} not merged {sorted(notm)}")
    say(f"merge cmd -> merged min: median {med(m2m):.0f} p90 {p90(m2m):.0f}; open -> merged median {med(o2m):.0f}; "
        f"first activity in window -> merge cmd median {med(s2m):.0f} (n={len(s2m)})")
    inwin = lambda ts: bool(ts) and not out_of(ts[:19])
    gm = [p for p in prs.values() if inwin(p.get("mergedAt"))]
    opened = sum(inwin(p.get("createdAt")) for p in prs.values())
    say(f"host: merged in window {len(gm)} opened {opened}")
    cost = {r["session"]: float(r["usd"] or 0) for r in mine or s}
    # the $ paid for the PRs those sessions merged in other repos too (their merge isn't checked: PRS_JSON lacks them)
    away = {r["id"] for r in tsv(d, "units.tsv") if r["kind"] == "merge" and r["session"] in cost and num(r).isdigit()
            and repo and "#" in r["id"] and r["id"].rpartition("#")[0] != repo}
    claude = len(seen) - len(gem) - len(other) + len(away)
    say(f"Claude $ per Claude-merged PR ({f'sessions started in {name}' if mine else 'every session'}): "
        f"{f'{usd_all / claude:.2f}' if claude else '-'} (${usd_all:.2f}, rates {rates_of(s)}, n={claude}, {len(away)} of them in other repos"
        + (f"; {len(other)} more merged by sessions started elsewhere, left out with their $" if other else "") + ")")
    obj = {"totals": {
        "merge_rows": len(ms), "distinct": len(nums), "duplicates": sorted(n for n, c in nums.items() if c > 1), "not_merged": sorted(notm),
        "command_to_merged_min_median": some(m2m, med), "command_to_merged_min_p90": some(m2m, p90),
        "open_to_merged_min_median": some(o2m, med), "start_to_command_min_median": some(s2m, med), "start_to_command_n": len(s2m),
        "host_merged": len(gm), "host_opened": opened, "claude_usd_per_pr": round(usd_all / claude, 2) if claude else None,
        "claude_usd": round(usd_all, 2), "claude_merged": claude, "claude_merged_other_repos": len(away),
        "claude_merged_elsewhere": len(other), "claude_scope": name if mine else None, "rates": rates_of(s)}, "gemini": None}
    # a run without an end lasted at most AGY_TIMEOUT (2h); its worktree is in its repo, its root may be a parent folder
    ran = [r for r in agy_runs() if (r["end_at"] or r["at"] + 7200) >= CUT and (not PROJECT_ROOT or PROJECT_ROOT(r["root"]))
           and (not name or name in (r["wt"] or r["root"]).split("/"))]
    if gem or ran:
        coord = sum(cost[os.path.basename(f)[:8]] for f in transcripts()
                    if os.path.basename(f)[:8] in cost and scan(f)["kind"] == "coordinator")
        rev = {r["session"] for r in tsv(d, "units.tsv") if r["kind"] == "post" and num(r).isdigit()
               and any(m["session"] == "gemini" and same_pr(r["id"], m["id"]) for m in ms)}
        rev |= {r["session"] for r in mine or s if (m := re.search(   # REVIEW_NAME, or review-N with no repo
                    r"review-(?!prev-\d+$)(?:([\w.-]+?)-)??(\d+)(?:-r\d+)?(?:-prev-\d+)?$", r["name"]))
                and int(m.group(2)) in gem and (not repo or m.group(1) in (None, repo.split("/")[-1]))}
        pool, read = pool_used(ran), [r for r in ran if r["pool"] == "gemini" and None not in (r["u0"], r["u1"], r["end_at"])]
        about = "~" if any(r["nudges"] for r in read) else ""
        obj["gemini"] = {"merged": len(gem), "runs": len(ran), "pool_pct": pool, "pool_pct_about": bool(about), "pool_read": len(read),
                         "reviewing_usd": round(sum(cost.get(x, 0) for x in rev), 2), "reviewing_sessions": len(rev), "coordinating_usd": round(coord, 2)}
        say(f"Gemini, apart: merged {len(gem)}, runs {len(ran)}, weekly pool used {'-' if pool is None else f'{about}{pool}%'} (read on {len(read)}); its "
            f"Claude-side overhead, inside the Claude $ above: reviewing ${sum(cost.get(x, 0) for x in rev):.2f} ({len(rev)} "
            f"sessions), coordinating a share of the coordinators' ${coord:.2f} (all tasks, not split)")
    obj["quality"], obj["kinds"] = quality(ms, prs, s, runs_json, repo, say)
    if JSON:
        print(json.dumps(obj))


def quality(ms, prs, s, runs_json, repo, say):
    """Per merged PR of the merge rows: CI runs on its branch from its opening to its merge that failed (re-runs that
    failed too), CI flakes (re-runs that passed on the same commit), first-try green when neither (`-` without
    RUNS_JSON, runs, or for a fork's PR), review rounds sent back (CHANGES_REQUESTED reviews, or a sessions.tsv
    review session's round K, review-REPO-N-rK, past the first; only with OWNER/REPO, whose REPO it must be), and
    follow-ups opened by the window's end: a later PR on the same branch (the task reopened) or one whose title or body
    says fixes/reverts/follow-up next to #N. Its kind is the merging session's, as spend reads it (`host`: a reviewer
    merged; `gemini`: a Gemini run did; `unknown`: no transcript). Then one line per kind, with n and the merging sessions' median $ per PR merged.
    SAY prints a line; returns the same as dicts, per PR and per kind (merges --json)."""
    runs = collections.defaultdict(list)
    for r in json.load(open(runs_json)) if runs_json else []:
        runs[r.get("headBranch")].append(r)
    usd = {r["session"]: float(r["usd"] or 0) for r in s}
    rerev = {}   # PR number: its highest review round a session was named for
    for m in (REVIEW_NAME.search(r.get("name") or "") for r in s):
        if m and repo and m.group(1) == repo.split("/")[-1]:
            rerev[int(m.group(2))] = max(rerev.get(int(m.group(2)), 1), int(m.group(3) or 1))
    sids = {r["session"] for r in ms}
    kinds = {os.path.basename(f)[:8]: scan(f)["kind"] for f in transcripts() if os.path.basename(f)[:8] in sids}
    rows, prows, krows, seen = [], [], [], set()
    for r in ms:
        n = int(r["id"].rpartition("#")[2])
        p = prs.get(n) or {}
        if n in seen or not p.get("mergedAt"):
            continue
        seen.add(n)
        br, done, fork = p.get("headRefName"), p["mergedAt"], p.get("isCrossRepository")
        # a reused branch: runs after its previous PR's merge only
        prev = max([q["mergedAt"] for q in prs.values() if q.get("headRefName") == br and q.get("mergedAt")
                    and q["mergedAt"] < done] + [p.get("createdAt") or ""])
        rs = [] if fork else [x for x in runs.get(br, []) if prev <= (x.get("createdAt") or "") <= done]
        # gh lists a run's last attempt only: a re-run means an earlier attempt didn't pass. One that then passed (same
        # commit) is a CI flake, not a red the PR caused.
        reruns = lambda x: max(0, (x.get("attempt") or 1) - 1)
        flakes = sum(reruns(x) for x in rs if x.get("conclusion") == "success")
        fails = sum((x.get("conclusion") in ("failure", "timed_out", "startup_failure")) + reruns(x)
                    for x in rs if x.get("conclusion") != "success")
        # review rounds: the host's CHANGES_REQUESTED, or a re-review session (review-REPO-N-rK: K-1 rounds sent back)
        rounds = max(sum(v.get("state") == "CHANGES_REQUESTED" for v in p.get("reviews") or []), rerev.get(n, 1) - 1)
        fix = re.compile(rf"(?i)\b(fix(es)?|reverts?|follow-?up( to| for| of)?)\W+(\S+\W+)?#{n}\b|#{n}\b\W+follow-?up\b")
        fu = [q["number"] for q in prs.values() if done < (q.get("createdAt") or "") <= END_ISO + "Z"
              and ((q.get("headRefName") == br and not fork and not q.get("isCrossRepository"))
                   or fix.search(f"{q.get('title', '')}\n{q.get('body') or ''}"))]
        sid = r["session"]
        kind = kinds.get(sid) or (sid if sid in ("host", "gemini") else "unknown")
        rows.append([kind, n, fails if rs else None, rounds, fu, sid, flakes])
        prows.append({"pr": n, "kind": kind, "ci_failed": fails if rs else None, "ci_flakes": flakes if rs else None,
                      "first_try_green": not fails and not flakes if rs else None, "rounds": rounds, "follow_ups": fu})
        say("\t".join(map(str, ["quality", f"#{n}", kind, "-" if not rs else fails, "-" if not rs else flakes,
                                "-" if not rs else int(not fails and not flakes), rounds, ",".join(f"#{x}" for x in fu) or "-"])))
    merged = collections.Counter(x[5] for x in rows)
    for k in sorted({x[0] for x in rows}):
        g = [x for x in rows if x[0] == k]
        ci = [x for x in g if x[2] is not None]
        cost = [usd[x[5]] / merged[x[5]] for x in g if x[5] in usd and x[5] in kinds]
        row = {"kind": k, "n": len(g), "first_try_green": sum(not x[2] and not x[6] for x in ci), "ci_measured": len(ci),
               "green_on_rerun": sum(not x[2] and x[6] > 0 for x in ci), "red": sum(x[2] > 0 for x in ci),
               "changes_requested": sum(x[3] for x in g), "changes_requested_prs": sum(x[3] > 0 for x in g),
               "follow_up_prs": sum(bool(x[4]) for x in g), "usd_per_pr_median": round(med(cost), 2) if cost else None}
        krows.append(row)
        say(f"quality {k} n={row['n']}: first-try green {row['first_try_green']}/{row['ci_measured']}, green on a "
            f"flake's rerun {row['green_on_rerun']}, red {row['red']}, changes requested "
            f"{row['changes_requested']} in {row['changes_requested_prs']} PRs, follow-up {row['follow_up_prs']}, "
            f"merging session's $ per PR merged median {f'{med(cost):.2f}' if cost else '-'}")
    return prows, krows


TEST_RX = [(k, re.compile(rx)) for k, rx in [
    ("shell-suite", r"\S*\.test\.sh\b"), ("plugin-test", r"claude plugin (?:test|validate)"), ("tsc", r"\btsc\b"),
    ("scrub", r"scrub-check"), ("js-test", r"\b(?:npm|pnpm|yarn|bun|npx)\b[^|;&]*\b(?:test|jest|vitest|lint|typecheck|build)\b"),
    ("pytest", r"\bpytest\b|python3? -m (?:pytest|unittest)"), ("go-test", r"\bgo (?:test|build|vet)\b"),
    ("cargo", r"\bcargo (?:test|build|check|clippy)\b"), ("gradle", r"gradlew?\b[^|;&]*\b(?:test|build|check|assemble)"),
    ("mvn", r"\bmvn\b"), ("dotnet", r"\bdotnet (?:test|build)\b"), ("make", r"\bmake (?:test|check|build)\b"),
    ("playwright", r"playwright test")]]
RATE = re.compile(r"rate limit|HTTP 429|submitted too quickly|abuse detection|rate.?limited", re.I)
CMDPOS = r"(?:^|[;&|(`{\n]|\bthen|\bdo|\bif|\buntil|\bwhile|\$\()\s*(?:\w+=\S+\s+)*"   # where a command starts
GH = re.compile(CMDPOS + r"(?:rtk\s+(?:proxy\s+)?)?gh\s+(\w+)(?:\s+(\w[\w-]*))?")
# A task's --handover, or an old coordinator's --successor (not the successor's own --started, nor --done), run as a
# command: not the words inside a grep pattern, a commit message or a PR title
PLAN_DONE = re.compile(r"--plan\b[\s\S]*--done\b|(?:\bswarm|\$\{?\w+\}?)[\"']?\s+plan\s+done\b")
PLAN_CHECK = re.compile(r"--plan\s+[\"']?(?:[^\s\"']*/)?([^\s\"'/]+)\.md[\"']?\s+--check\b|\bplan\s+check\s+[\"']?(?:[^\s\"']*/)?([^\s\"'/]+)\.md\b")
HANDOVER = re.compile(CMDPOS + r"(?:env\s+(?:-u\s+\S+\s+|\w+=\S+\s+)*)?(?:bash\s+)?[\"']?(?:[^\s;&|\"']*-status|(?:[^\s;&|\"']*/)?swarm|\$\{?\w+\}?)[\"']?\s+(?:--|session\s+(?=h)|coord\s+(?=s))(handover|successor)\b(?!\s+(?:--)?(?:started|done)\b)")
SUITE = re.compile(r"(?:^|[;&|(){\n]|\bthen|\bdo|\btime|\bexec)\s*(?:\w+=\S+\s+)*(?:(?:bash|sh|zsh)\s+(?:-\w+\s+)*)?[\"']?([^\s=\"']*\.test\.sh)[\"']?([^;&|)\n]*)")


def suite_runs(cmd):
    """The *.test.sh files a command runs (in command position, or bash's argument; a variable holding one is
    resolved), as 'name:full' or 'name:<n sections>'. A grep, sed or cat of the file is not a run."""
    var = dict(re.findall(r"\b(\w+)=[\"']?(\S*\.test\.sh)\b", cmd))
    c = re.sub(r"\$\{?(\w+)\}?", lambda m: var.get(m.group(1), m.group(0)), cmd)
    out = []
    for path, rest in SUITE.findall(c):
        args = re.split(r"\d*[<>]", rest)[0].split()   # sections named before any redirect
        out.append(f"{os.path.basename(path)}:{len(args) or 'full'}")
    return out


def account_dirs():
    """Account dirs ($CLAUDE_CONFIG_DIR, ~/.claude, ~/.claude-*) as (label, path), each once; label ~/.claude-work style."""
    out, seen = [], set()
    for d in [os.environ.get("CLAUDE_CONFIG_DIR") or "", f"{HOME}/.claude"] + sorted(glob.glob(f"{HOME}/.claude-*")):
        p = os.path.abspath(os.path.expanduser(d)) if d else ""
        if p and os.path.isdir(p) and p not in seen:
            seen.add(p)
            out.append(("~" + p[len(HOME):] if p.startswith(HOME + "/") else p, p))
    return out


def spend_extract(d):
    """One pass over the window's transcripts (main threads and subagents) into DIR/spend-{req,sess,wakes,ev}.tsv:
    a row per request, session, wake (what started a turn) and event (test run, gh call, handover, compaction, rate
    limit). Snippets are capped at 80 chars. Each request's account: its owner uuid, voted to an account dir by the
    jobs/<id8>/state.json that dir holds and by a transcript tree only that dir holds."""
    jobs, holds = {}, collections.defaultdict(set)
    for label, p in account_dirs():
        holds[os.path.realpath(f"{p}/projects")].add(label)
        for sp in glob.glob(f"{p}/jobs/*/state.json"):
            try:
                s = json.load(open(sp))
            except (OSError, ValueError):
                continue
            fl = (s.get("respawnFlags") if isinstance(s, dict) else None) or []
            flag = lambda k: next((fl[i + 1] for i in range(len(fl) - 1) if fl[i] == k), "")
            jobs.setdefault(os.path.basename(os.path.dirname(sp)), {})[label] = (flag("--model"), flag("--effort"))
    home_enc = re.sub(r"[^A-Za-z0-9]", "-", HOME) + "-"
    clip80 = lambda s: clip(s, 80).strip()
    h8 = lambda s: hashlib.sha1(re.sub(r"\s+", " ", s).encode()).hexdigest()[:8]
    votes, sess_acct, req_rows, sess_rows, wake_rows, ev_rows = collections.defaultdict(collections.Counter), {}, [], [], [], []
    done = set()
    for f in transcripts():
        sid = os.path.basename(f)[:8]
        proj = os.path.basename(os.path.dirname(f)).replace(home_enc, "")
        st = dict(owner="", name="", names=[], first="", entry="", coord=False, turn=0, trig="start", flag="first",
                  owners=[], tl=[], edit="")
        calls, bgids, seen, best, rows, wakes, evs, mine = {}, {}, set(), {}, [], [], [], set()

        def wake(o, trig, cls, txt, hashed=None):
            st["turn"] += 1
            st["trig"] = trig
            ts = (o.get("timestamp") or "")[:19]
            if not out_of(ts) and not cp:
                wakes.append([sid, st["turn"], ts, trig, cls, len(txt), h8(hashed if hashed is not None else txt), clip80(txt)])

        for _, o in lines(f):
            if not isinstance(o, dict):
                continue
            cp = copied(o, done, mine)   # a fork's copy of its parent's history: its requests, wakes and events are the parent's
            t, ts = o.get("type"), (o.get("timestamp") or "")[:19]
            if t == "session-owner":
                st["owner"] = o.get("accountUuid") or st["owner"]
                if st["owner"] and st["owner"] not in st["owners"][-1:]:
                    st["owners"].append(st["owner"])
                continue
            if t in ("agent-name", "custom-title"):
                n = o.get("agentName") or o.get("customTitle") or ""
                st["name"] = n or st["name"]
                if n and n not in st["names"]:
                    st["names"].append(n)
                continue
            if o.get("isSidechain"):
                continue
            st["entry"] = st["entry"] or o.get("entrypoint") or ""
            m = o.get("message") or {}
            c = m.get("content")
            inwin = not out_of(ts) and not cp
            if t == "system":
                sub = o.get("subtype")
                if sub == "compact_boundary":
                    cm = o.get("compactMetadata") or {}
                    if inwin:
                        evs.append([sid, ts, "compact", str(cm.get("trigger") or ""), "", "", cm.get("preTokens") or "", "", "", ""])
                    st["flag"] = "postcompact"
                elif sub == "scheduled_task_fire":
                    wake(o, "cron", "cron", str(o.get("content") or ""))
            elif t == "user":
                blocks = [b for b in c if isinstance(b, dict)] if isinstance(c, list) else []
                results = [b for b in blocks if b.get("type") == "tool_result"]
                txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in blocks if b.get("type") == "text")
                for b in results:
                    call = calls.pop(b.get("tool_use_id"), None)
                    if not call:
                        continue
                    rc = b.get("content")
                    rt = rc if isinstance(rc, str) else " ".join(x.get("text", "") for x in rc or [] if isinstance(x, dict))
                    dur = ep(ts) - ep(call["ts"]) if ts and call["ts"] else ""
                    err = int(bool(b.get("is_error")))
                    mm = re.search(r"with ID: (\w+)", rt) if call["bg"] else None
                    if mm:
                        bgids[mm.group(1)] = call
                    for typ, cls in call["tags"] if not cp and not out_of(call["ts"]) else []:
                        if not (mm and typ == "test"):   # a background test is logged when its notice comes
                            # Desktop's --successor exits 2 by design: it prints the start_session call to make
                            e2 = 0 if cls == "successor" and "start_session" in rt else err
                            # a failed handover or gh call keeps its first line of output (none: its exit code), paths
                            # cut to their file, so 80 characters still say why it failed (issue 459)
                            why = ""
                            if typ in ("handover", "gh") and e2:
                                ls = [x for x in rt.splitlines() if x.strip()]
                                why = next((x for x in ls if not x.startswith("Exit code")), "") or (ls[0] + ", no output" if ls else "")
                                why = clip80(re.sub(r"\S*/", "", re.sub(r"^PreToolUse:\w+ hook error: ", "", why)))
                            evs.append([sid, call["ts"], typ, cls, dur, e2, len(rt), int(call["bg"]), call["cmd"],
                                        call["what"] if typ == "test" else why])
                    rl = RATE.search(rt)
                    if rl and inwin and (call["gh"] or re.search(r"github|GraphQL", rt)):
                        evs.append([sid, ts, "ratelimit", call["gh"] or "-", dur, err, len(rt), int(call["bg"]), call["cmd"],
                                    clip80(rt[max(0, rl.start() - 40): rl.start() + 60])])
                if results or o.get("toolUseResult") or not txt.strip():
                    continue
                ok = (o.get("origin") or {}).get("kind") if isinstance(o.get("origin"), dict) else ""
                if o.get("isCompactSummary") or txt.startswith(("This session is being continued from a previous conversation",
                                                                 "Base directory for this skill:")):
                    continue
                if ok == "task-notification" or "<task-notification>" in txt:
                    tid = (re.search(r"<task-id>(\w+)</task-id>", txt) or [None, ""])[1]
                    summ = (re.search(r"<summary>([\s\S]*?)</summary>", txt) or [None, ""])[1]
                    status = (re.search(r"<status>(\w+)</status>", txt) or [None, ""])[1]
                    call, cls = bgids.pop(tid, None), "other"
                    if call:
                        cls = next((c2 for t2, c2 in call["tags"] if t2 == "test"), None)
                        cls = "test:" + cls if cls else ("watch" if "--watch" in call["cmd"] and "status" in call["full"] or "swarm status watch" in call["full"] else
                                                          "gh-wait" if call["gh"] else "sleep" if re.search(r"\bsleep\b", call["full"]) else "other")
                        for typ, c2 in call["tags"] if not cp and not out_of(call["ts"]) else []:
                            if typ == "test":
                                evs.append([sid, call["ts"], "test", c2, ep(ts) - ep(call["ts"]) if ts and call["ts"] else "",
                                            int(status not in ("completed", "")), len(txt), 1, call["cmd"], call["what"]])
                    elif "agent" in summ.lower() or tid.startswith("a") and len(tid) > 12:
                        cls = "subagent"
                    wake(o, "bgtask", cls, summ or txt, summ or txt)
                elif ok == "peer" or "cross-session-message" in txt:
                    frm = (re.search(r'from-name="([^"]*)"', txt) or [None, ""])[1]
                    body = re.sub(r"^[\s\S]*?<cross-session-message[^>]*>", "", txt)
                    wake(o, "xmsg", "from:" + ("coordinator" if "coordinator" in frm else "worker" if frm else "?"), body, body)
                elif "<bash-input>" in txt:
                    wake(o, "human", "ran", txt)
                elif txt.startswith("<") or o.get("isMeta"):
                    if o.get("promptSource") == "system" and not txt.startswith("<"):
                        wake(o, "system", "meta-prompt", txt)   # a respawn's "Continue …" and the like
                    elif re.match(r"<command-(name|message)>", txt):
                        wake(o, "human", "slash", txt)
                elif not st["first"]:
                    st["first"] = txt
                    wake(o, "start", "brief", txt)
                else:
                    wake(o, "human", "pane" if txt.startswith(("Coordinator pane", "Approval pane")) else "typed", txt)
            elif t == "assistant":
                for b in c if isinstance(c, list) else []:
                    if not isinstance(b, dict) or b.get("type") != "tool_use":
                        continue
                    nm, inp = b.get("name", ""), b.get("input") or {}
                    if nm in ("Edit", "Write", "NotebookEdit") and not st["edit"]:
                        st["edit"] = ts
                    cmd = str(inp.get("command", ""))
                    st["coord"] = coord_of(st["coord"], nm, cmd)
                    if nm != "Bash":
                        continue
                    tags = [("test", k) for k, rx in TEST_RX if rx.search(cmd)][:1]
                    what = ""
                    if tags and tags[0][1] == "shell-suite":
                        what = ",".join(suite_runs(cmd))
                        tags = tags if what else []
                    ghs = [f"gh {g.group(1)} {g.group(2) or ''}".strip() for g in GH.finditer(cmd)]
                    tags += [("gh", x) for x in ghs]
                    gh = ghs[0] if ghs else ""
                    if hm := HANDOVER.search(cmd):
                        tags.append(("handover", "escalate" if "--escalate" in cmd else hm.group(1)))
                    calls[b.get("id")] = dict(ts=ts, bg=bool(inp.get("run_in_background")), tags=tags, gh=gh, cmd=clip80(cmd),
                                              full=cmd[:2000], what=what)
                mdl, rid, u = m.get("model"), o.get("requestId") or m.get("id"), m.get("usage") or {}
                if mdl == "<synthetic>" or not rid or not u or cp:
                    continue
                if u.get("output_tokens", 0) >= best.get(rid, {}).get("output_tokens", -1):
                    best[rid] = u   # a request's lines repeat its usage as it streams: the most output is the final one
                if rid in seen:
                    continue
                seen.add(rid)
                if inwin:
                    rows.append(dict(rid=rid, ts=ts, owner=st["owner"], model=mdl or "", effort=o.get("effort") or "",
                                     turn=st["turn"], trig=st["trig"], flag=st["flag"]))
                st["flag"] = ""
                st["tl"].append((ts, st["owner"]))
        done |= mine
        subs = sub_requests(f, done)
        if not rows:
            continue
        held = holds.get(os.path.dirname(os.path.dirname(f)), set()) if len(holds.get(os.path.dirname(os.path.dirname(f)), ())) == 1 else set()
        j = jobs.get(sid, {})
        voted = held | (set(j) if len(j) == 1 else set())
        if len(voted) == 1:
            sess_acct[sid] = next(iter(voted))
            for ow in st["owners"]:   # shortcut: a session that moved accounts votes every owner; the majority decides
                votes[ow][sess_acct[sid]] += 1
        prev = None
        for r in rows:
            u = best[r["rid"]]
            gap = ep(r["ts"]) - ep(prev) if prev and r["ts"] else ""
            prev = r["ts"] or prev
            req_rows.append([sid, 0, r["ts"], r["owner"], r["model"], r["effort"], *req_tokens(u)[:3],
                             u.get("cache_creation_input_tokens", 0), (u.get("cache_creation") or {}).get("ephemeral_5m_input_tokens", 0),
                             ctx_of(u), round(req_usd(u, r["model"]), 5), r["turn"], r["trig"], gap, r["flag"]])
        tl_ts = [x[0] for x in st["tl"]]
        for _, reqs in subs:
            prev = None
            for r in reqs.values():
                ts, u = r["ts"], r["u"]
                if out_of(ts):
                    continue
                k = bisect.bisect_right(tl_ts, ts) - 1
                owner = st["tl"][max(k, 0)][1] if st["tl"] else st["owner"]
                gap = ep(ts) - ep(prev) if prev and ts else ""
                prev = ts or prev
                req_rows.append([sid, 1, ts, owner, r["model"], r["effort"], *req_tokens(u)[:3], u.get("cache_creation_input_tokens", 0),
                                 (u.get("cache_creation") or {}).get("ephemeral_5m_input_tokens", 0), ctx_of(u),
                                 round(req_usd(u, r["model"]), 5), 0, "subagent", gap, ""])
        first = st["first"]
        mark = lambda rx: (re.search(rx, first, re.M) or [None, ""])[1]
        jm = next((v[0] for v in j.values() if v[0]), "")
        je = next((v[1] for v in j.values() if v[1]), "")
        tss = [r["ts"] for r in rows if r["ts"]]
        sess_rows.append([proj, sid, st["name"], kind_of(first, st["name"], st["coord"]), brief_key(first), st["entry"], mark(SUP.pattern),
                          "+".join(sorted(j)), jm, je, min(tss, default=""), max(tss, default=""),
                          "+".join(x[:8] for x in st["owners"]), "|".join(st["names"])[:120], st["edit"]])
        wake_rows += wakes
        ev_rows += evs
    own = {ow: c.most_common(1)[0][0] for ow, c in votes.items()}
    for r in req_rows:
        r[3] = own.get(r[3]) or sess_acct.get(r[0]) or "?"
    for name, head, rows in (
            ("req", "sid sub ts acct model effort inp out cr cw cw5 ctx usd turn trig gap_s flag", req_rows),
            ("sess", "project sid name kind task entry sup job_accts job_model job_effort ts0 ts1 owners names first_edit", sess_rows),
            ("wakes", "sid turn ts trig class chars hash snippet", wake_rows),
            ("ev", "sid ts type class dur_s err chars bg detail what", ev_rows)):
        with open(os.path.join(d, f"spend-{name}.tsv"), "w") as out:
            out.write("\t".join(head.split()) + "\n")
            for r in rows:
                out.write("\t".join(str(x).replace("\t", " ").replace("\n", " ") for x in r) + "\n")


def spend(*a):
    """Where the window's spend went (Markdown): by account, project, session, kind, model, trigger and context size,
    then rebuilds of big contexts, wakes, test runs, gh calls and handovers. Writes DIR/spend-*.tsv first."""
    if len(a) not in (1, 2):
        sys.exit("usage: retro.py spend [days=7] DIR")
    days, d = a if len(a) == 2 else (7, a[0])
    if not re.fullmatch(r"[\d.]+", str(days)):   # DIR [days] too
        days, d = d, days
    window(days)
    os.makedirs(d, exist_ok=True)
    spend_extract(d)
    days = float(days)
    sess = {s["sid"]: s for s in tsv(d, "spend-sess.tsv")}
    home_enc = re.sub(r"[^A-Za-z0-9]", "-", HOME) + "-"
    proj = lambda folder: re.sub(r"--(claude-)?worktrees-.*", "", folder.replace(home_enc, "")) or "?"
    req = tsv(d, "spend-req.tsv")
    for r in req:
        for k in ("inp", "out", "cr", "cw", "cw5", "ctx", "turn"):
            r[k] = int(r[k] or 0)
        r["usd"], r["sub"] = float(r["usd"]), r["sub"] == "1"
        s = sess.get(r["sid"], {})
        r["proj"], r["kind"] = proj(s.get("project", "?")), "subagent" if r["sub"] else s.get("kind", "?")
        r["gap"] = int(r["gap_s"]) if r["gap_s"] else None
        m = r["model"]
        # $ by token type; a 5-minute cache write costs 0.625 of a 1-hour one; the rest is advisor calls
        r["$in"], r["$out"], r["$cr"] = usd(r["inp"], 0, 0, 0, m), usd(0, r["out"], 0, 0, m), usd(0, 0, r["cr"], 0, m)
        r["$cw1"], r["$cw5"] = usd(0, 0, 0, r["cw"] - r["cw5"], m), usd(0, 0, 0, r["cw5"] * 0.625, m)
        r["$rest"] = r["usd"] - r["$in"] - r["$out"] - r["$cr"] - r["$cw1"] - r["$cw5"]
    main = [r for r in req if not r["sub"]]
    TOTAL = sum(r["usd"] for r in req) or 1
    accts = sorted({r["acct"] for r in req})
    out = []
    say = out.append
    fmt = lambda c: (f"{c:,.2f}" if abs(c) < 100 else f"{c:,.0f}") if isinstance(c, float) else f"{c:,}" if isinstance(c, int) else str(c)
    pct = lambda a, b: f"{100 * a / b:.0f}%" if b else "-"
    Mt = lambda n: round(n / 1e6, 1)
    BY = ["requests", "$", "% of $", "avg ctx", "$ per request"]
    model = lambda r: r["model"].replace("claude-", "")
    skind = lambda sid: sess.get(sid, {}).get("kind", "?")
    sname = lambda sid: sess.get(sid, {}).get("name", "?")

    def table(title, head, rows, note=""):
        say(f"\n## {title}\n")
        if note:
            say(note + "\n")
        say("| " + " | ".join(head) + " |")
        say("|" + "---|" * len(head))
        for row in rows:
            say("| " + " | ".join(fmt(c) for c in row) + " |")

    def by(rows, key, top=None):
        """(key, requests, $, share %, average ctx, $ per request), biggest $ first."""
        g = collections.defaultdict(lambda: [0, 0.0, 0])
        for r in rows:
            v = g[key(r)]
            v[0] += 1; v[1] += r["usd"]; v[2] += r["ctx"]
        t = sorted(([k, n, u, 100 * u / TOTAL, c // n, u / n] for k, (n, u, c) in g.items()), key=lambda x: -x[2])
        return t[:top] if top else t

    say(f"# Spend, {CUT_ISO} → {END_ISO[:16]} (UTC)\n")
    say(f"{len(req):,} requests, ${sum(r['usd'] for r in req):,.0f}, {len({r['sid'] for r in req})} sessions. $ is the list price "
        f"of the tokens (retro.py's rates {RATES_ID}), a proxy for the plan limit, whose formula isn't visible.")
    wins = [("all accounts", None)] + [(a_, a_) for a_ in accts]
    rows = []
    for name, acct in wins:
        w = [r for r in req if acct is None or r["acct"] == acct]
        u = sum(r["usd"] for r in w)
        rows.append([name, len(w), len({r["sid"] for r in w}), Mt(sum(r["inp"] for r in w)), Mt(sum(r["out"] for r in w)),
                     Mt(sum(r["cr"] for r in w)), Mt(sum(r["cw"] for r in w)), u, u / days])
    table("Accounts", ["account", "requests", "sessions", "in Mtok", "out Mtok", "cache read Mtok", "cache write Mtok", "$", "$ per day"], rows)
    for name, acct in wins:
        table(f"Projects: {name}", ["project"] + BY, by([r for r in req if acct is None or r["acct"] == acct], lambda r: r["proj"], 10))
    dd = collections.defaultdict(lambda: [collections.Counter(), 0, set(), 0])
    for r in req:
        v = dd[r["ts"][:10]]
        v[0][r["acct"]] += r["usd"]; v[1] += 1; v[2].add(r["sid"]); v[3] += r["flag"] == "first" and not r["sub"]
    table("$ per day and account (UTC days)", ["day", *accts, "all", "requests", "$ per request", "sessions active", "sessions started"],
          [[k, *[c[a_] for a_ in accts], sum(c.values()), n, sum(c.values()) / n, len(ss), st_] for k, (c, n, ss, st_) in sorted(dd.items())])

    def top_sessions(title, rows, n=15):
        g = collections.defaultdict(list)
        for r in rows:
            g[r["sid"]].append(r)
        t = []
        for sid, rs in sorted(g.items(), key=lambda kv: -sum(r["usd"] for r in kv[1]))[:n]:
            mn = [r for r in rs if not r["sub"]]
            me = collections.Counter((model(r), r["effort"]) for r in mn or rs).most_common(1)[0][0]
            t.append([rs[0]["proj"], sid, sname(sid), skind(sid), rs[0]["acct"], " ".join(me), len(rs),
                      sum(r["ctx"] for r in mn) // max(len(mn), 1), sum(r["usd"] for r in rs), sum(r["usd"] for r in rs if r["sub"])])
        table(title, ["project", "sid", "name", "kind", "account", "model effort", "requests", "avg ctx (main)", "$", "of it subagents $"], t)

    top_sessions("Top 15 sessions", req)
    for a_ in accts if len(accts) > 1 else []:
        top_sessions(f"Top 10 sessions: {a_}", [r for r in req if r["acct"] == a_], 10)
    nsess = collections.Counter(skind(s) for s in {r["sid"] for r in main})
    table("Session kind (subagents as their own row)", ["kind", "sessions"] + BY, [[k, nsess.get(k, "-"), *v] for k, *v in by(req, lambda r: r["kind"])])
    table("Model × effort", ["model", "effort", "thread"] + BY,
          [[*k, *v] for k, *v in by(req, lambda r: (model(r), r["effort"] or "-", "sub" if r["sub"] else "main"), 20)])
    ty = [("input", "$in", "inp"), ("output", "$out", "out"), ("cache read", "$cr", "cr"), ("cache write 1h", "$cw1", None),
          ("cache write 5m", "$cw5", "cw5"), ("advisor", "$rest", None)]
    tok = lambda k, f: sum(r[f] for r in req) if f else sum(r["cw"] - r["cw5"] for r in req) if k == "$cw1" else 0
    nm = max(len(main), 1)
    table("$ by token type", ["type", "Mtok", "$", "% of $", "main $", "subagents $"],
          [[n, Mt(tok(k, f)), sum(r[k] for r in req), 100 * sum(r[k] for r in req) / TOTAL, sum(r[k] for r in main),
            sum(r[k] for r in req if r["sub"])] for n, k, f in ty],
          f"Main thread: average context {sum(r['ctx'] for r in main) // nm:,}, median {int(med([r['ctx'] for r in main])):,}; "
          f"average cache read per request {sum(r['cr'] for r in main) // nm:,} tokens (${sum(r['$cr'] for r in main) / nm:.3f}), "
          f"average output {sum(r['out'] for r in main) // nm:,} tokens (${sum(r['$out'] for r in main) / nm:.3f}).")
    table("By trigger of the turn", ["trigger"] + BY, by(req, lambda r: r["trig"]))
    table("Main thread against subagents", ["thread", "model"] + BY, [[*k, *v] for k, *v in by(req, lambda r: ("sub" if r["sub"] else "main", model(r)))])
    ctxb = lambda r: "<50K" if r["ctx"] < 5e4 else "50-100K" if r["ctx"] < 1e5 else "100-150K" if r["ctx"] < 1.5e5 else "150K+"
    ORD = ["<50K", "50-100K", "100-150K", "150K+", "none", "< 5 min", "5-60 min", "> 60 min"]
    table("Main-thread requests by context size", ["context"] + BY, sorted(by(main, ctxb), key=lambda x: ORD.index(x[0])))
    coord = [r for r in main if r["kind"] == "coordinator"]
    table("Coordinator sessions by model and effort", ["model", "effort"] + BY, [[*k, *v] for k, *v in by(coord, lambda r: (model(r), r["effort"]))])
    table("Coordinator sessions by day", ["day"] + BY, sorted(by(coord, lambda r: r["ts"][:10]), key=lambda x: x[0]))
    base = int(med([r["ctx"] for r in main if r["flag"] == "first"]))   # what a session reads before any work
    re_read = sum(usd(0, 0, min(base, r["cr"]), 0, r["model"]) for r in main)
    say(f"\nBase context (median at the first request of the sessions started in the window): {base:,} tokens. Re-reading it on "
        f"every main-thread request costs ${re_read:,.0f} ({pct(re_read, TOTAL)} of the window's $); each 1K off it saves "
        f"${sum(usd(0, 0, 1000, 0, r['model']) for r in main):,.0f} a window.")

    # rebuilds: a request that writes at least half of a context of 100K+ to the cache again
    extra = lambda r: r["$cw1"] + r["$cw5"] - usd(0, 0, r["cw"], 0, r["model"])   # the write, less what a cache read would have cost
    gapb = lambda r: "none" if r["gap"] is None else "< 5 min" if r["gap"] < 300 else "5-60 min" if r["gap"] < 3600 else "> 60 min"
    big = [r for r in req if r["cw"] >= r["ctx"] / 2 and r["ctx"] >= 100_000 and not r["flag"]]
    X = sum(extra(r) for r in big)

    def wrows(rows, key, top=None):
        g = collections.defaultdict(lambda: [0, 0, 0.0, 0.0])
        for r in rows:
            v = g[key(r)]
            v[0] += 1; v[1] += r["cw"]; v[2] += r["usd"]; v[3] += extra(r)
        t = sorted(([k, n, Mt(cw), u, x] for k, (n, cw, u, x) in g.items()), key=lambda x: -x[4])
        return t[:top] if top else t

    W1 = ["rebuilds", "cache write Mtok", "$ of these requests", "extra $ over a cache read"]
    say("\n# Rebuilds of big contexts\n")
    say(f"A rebuild: a request that writes at least half of a context of 100K+ to the cache again (not the first, not after a "
        f"compaction). {len(big)} rebuilds in {len({r['sid'] for r in big})} sessions, extra ${X:,.0f} ({pct(X, TOTAL)} of the "
        f"window's $); 5-minute writes are {pct(sum(r['cw5'] for r in big), sum(r['cw'] for r in big))} of their cache-write "
        f"tokens; subagents' rebuilds: {sum(r['sub'] for r in big)}.")
    table("Rebuilds by idle gap before the request", ["gap"] + W1, sorted(wrows(big, gapb), key=lambda x: ORD.index(x[0])))
    table("Rebuilds by trigger", ["trigger"] + W1, wrows(big, lambda r: r["trig"]))
    table("Rebuilds by account", ["account"] + W1, wrows(big, lambda r: r["acct"]))
    table("Rebuilds by session kind", ["kind"] + W1, wrows(big, lambda r: r["kind"]))
    table("Rebuilds by project", ["project"] + W1, wrows(big, lambda r: r["proj"], 8))
    table("Rebuilds: top sessions", ["sid", "name", "kind"] + W1, [[k, sname(k), skind(k), *v] for k, *v in wrows(big, lambda r: r["sid"], 12)])
    allw = collections.defaultdict(lambda: [0, 0, 0, 0.0])
    for r in main:
        if not r["flag"]:
            v = allw[gapb(r)]
            v[0] += 1; v[1] += r["cw"]; v[2] += r["ctx"]; v[3] += extra(r)
    table("All main-thread requests by idle gap (any context size)", ["gap", "requests", "cache write Mtok", "share of context rewritten", "extra $ over a cache read"],
          [[k, n, Mt(cw), pct(cw, cx), x] for k, (n, cw, cx, x) in sorted(allw.items(), key=lambda x: ORD.index(x[0]))],
          "Extra $ here counts every cache write, the ordinary growth of a turn too: the '> 60 min' row is the price of an expired cache.")
    moved = [s for s in sess.values() if s["sup"] in sess and sess[s["sup"]]["owners"] != s["owners"]]
    say(f"\nAccount moves (a successor under another owner than the session it supersedes): {len(moved)}"
        + (": " + ", ".join(f"{s['sid']} ({s['kind']})" for s in moved[:12]) if moved else "") + ".")

    say("\n# Wakes\n")
    rq = collections.defaultdict(list)
    for r in main:
        rq[r["sid"], r["turn"]].append(r)

    def wname(w):
        if (w["trig"], w["class"]) != ("bgtask", "other"):
            return w["class"]
        m = re.match(r'Background command "(\S+)', w["snippet"])
        word = (m.group(1) if m else w["snippet"].split(":")[0][:22]).lower()
        return "other:" + {"arm": "re-arm", "wait": "wait", "watch": "watch", "run": "run", "re-arm": "re-arm", "gh": "gh"}.get(word, "rest" if m else word)

    wakes = sorted(tsv(d, "spend-wakes.tsv"), key=lambda w: (w["sid"], w["ts"]))
    seen, G = set(), collections.defaultdict(lambda: {"n": 0, "reqs": 0, "usd": 0.0, "ctx": [], "noop": 0, "noop$": 0.0, "dup": 0, "dup$": 0.0, "none": 0})
    for w in wakes:
        rs = rq.get((w["sid"], int(w["turn"])), [])
        g, u = G[w["trig"], wname(w)], sum(r["usd"] for r in rs)
        w["usd"], w["noop"] = u, bool(rs) and len(rs) <= 2 and sum(r["out"] for r in rs) < 300
        g["n"] += 1; g["reqs"] += len(rs); g["usd"] += u
        if not rs:
            g["none"] += 1
        else:
            g["ctx"].append(rs[0]["ctx"])
            if w["noop"]:
                g["noop"] += 1; g["noop$"] += u
        if (w["sid"], w["hash"]) in seen:
            g["dup"] += 1; g["dup$"] += u
        seen.add((w["sid"], w["hash"]))
    tot = {k: sum(g[k] for g in G.values()) for k in ("n", "reqs", "usd", "noop", "noop$", "dup", "dup$", "none")}
    say(f"{tot['n']:,} wakes, {tot['reqs']:,} main-thread requests joined (${tot['usd']:,.0f}); {tot['none']} wakes with no request. "
        f"No-op wakes (at most 2 requests, under 300 output tokens): {tot['noop']:,}, ${tot['noop$']:,.0f}. "
        f"Duplicates (the same text woke the session before): {tot['dup']:,}, ${tot['dup$']:,.0f}.")
    table("Wakes by trigger and class", ["trigger", "class", "wakes", "requests", "requests per wake", "$", "$ per wake", "median ctx at first request",
                                         "no-op", "no-op $", "duplicate", "duplicate $"],
          [[t, c, g["n"], g["reqs"], g["reqs"] / g["n"], g["usd"], g["usd"] / g["n"], int(med(g["ctx"])), g["noop"], g["noop$"], g["dup"], g["dup$"]]
           for (t, c), g in sorted(G.items(), key=lambda kv: -kv[1]["usd"])])
    wk = collections.defaultdict(lambda: [0, 0.0, 0, 0.0])
    for w in wakes:
        v = wk[skind(w["sid"]), w["trig"]]
        v[0] += 1; v[1] += w["usd"]; v[2] += w["noop"]; v[3] += w["usd"] * w["noop"]
    table("Wakes by session kind and trigger", ["kind", "trigger", "wakes", "$", "no-op", "no-op $"],
          [[*k, *v] for k, v in sorted(wk.items(), key=lambda kv: -kv[1][1])][:14])
    op = collections.defaultdict(lambda: [0, 0.0, 0])
    for w in wakes:   # what the machine-written wakes say, digits and ids folded (a typed prompt's text stays out)
        if w["trig"] in ("system", "bgtask", "cron"):
            v = op[w["trig"], re.sub(r"[0-9a-f]{7,}|\d+", "#", w["snippet"])[:46]]
            v[0] += 1; v[1] += w["usd"]; v[2] += w["noop"]
    table("Machine-written wakes by their opening (top 40 by $)", ["trigger", "opening", "wakes", "$", "no-op"],
          [[*k, *v] for k, v in sorted(op.items(), key=lambda kv: -kv[1][1])][:40])

    say("\n# Test runs\n")
    ev = tsv(d, "spend-ev.tsv")
    tests = sorted((e for e in ev if e["type"] == "test"), key=lambda e: e["ts"])
    CAP = 3600   # shortcut: a run's length is capped at an hour for the overlap count (the longest span the Mac's sleep)
    for e in tests:
        e["d"] = int(e["dur_s"] or 0)
        e["t0"] = ep(e["ts"]); e["t1"] = e["t0"] + min(e["d"], CAP)
    for i, e in enumerate(tests):   # overlapped: another session's run was going at some point of this one
        e["ov"] = any(o["sid"] != e["sid"] and o["t0"] < e["t1"] and o["t1"] > e["t0"] for o in tests[max(0, i - 80):i + 80] if o is not e)
    peak = cur = 0
    for _, step in sorted([(e["t0"], 1) for e in tests if e["d"]] + [(e["t1"], -1) for e in tests if e["d"]]):
        cur += step
        peak = max(peak, cur)
    say(f"{len(tests):,} test runs, {sum(e['d'] for e in tests) / 60:,.0f} minutes, {sum(e['err'] == '1' for e in tests)} failed; "
        f"{sum(e['ov'] for e in tests)} overlapped another session's run; peak {peak} at once.")
    TH = ["runs", "minutes", "median s", "failed", "in background", "overlapped"]
    trow = lambda k, es: [k, len(es), sum(e["d"] for e in es) / 60, int(med([e["d"] for e in es])), sum(e["err"] == "1" for e in es),
                          sum(e["bg"] == "1" for e in es), sum(e["ov"] for e in es)]
    grp = lambda key, es: {k: [e for e in es if key(e) == k] for k in {key(e) for e in es}}
    table("Test runs by class", ["class"] + TH, sorted((trow(k, es) for k, es in grp(lambda e: e["class"], tests).items()), key=lambda x: -x[2]))
    sg = grp(lambda e: e["what"], [e for e in tests if e["class"] == "shell-suite"])
    table("Shell suites by run", ["suite:sections"] + TH, sorted((trow(k, es) for k, es in sg.items()), key=lambda x: -x[2])[:14])
    fulls = [k for k in sg if k.endswith(":full")]
    if fulls:
        name = max(fulls, key=lambda k: sum(e["d"] for e in sg[k]))   # the full suite that took the most minutes
        full = sg[name]
        real = [e for e in full if e["d"] >= 60]
        say(f"\nFull `{name[:-5]}` runs: {len(full)}; of them {len(real)} ran a minute or more ({sum(e['d'] for e in real) / 60:,.0f} minutes). "
            f"Median seconds alone {int(med([e['d'] for e in real if not e['ov']]))} (n={sum(not e['ov'] for e in real)}), "
            f"overlapped {int(med([e['d'] for e in real if e['ov']]))} (n={sum(e['ov'] for e in real)}).")
        fp = grp(lambda e: proj(sess.get(e["sid"], {}).get("project", "?")), full)
        table(f"Full {name[:-5]} runs by project", ["project", "runs", "minutes", "sessions"],
              [[p, len(es), sum(e["d"] for e in es) / 60, len({e["sid"] for e in es})] for p, es in sorted(fp.items(), key=lambda kv: -len(kv[1]))])
        table(f"Full {name[:-5]} runs by day", ["day", "runs", "minutes"],
              [[k, len(es), sum(e["d"] for e in es) / 60] for k, es in sorted(grp(lambda e: e["ts"][:10], full).items())])
        fs = grp(lambda e: e["sid"], full)
        table(f"Full {name[:-5]} runs: top sessions", ["sid", "name", "kind", "runs", "minutes", "failed"],
              [[k, sname(k), skind(k), len(es), sum(e["d"] for e in es) / 60, sum(e["err"] == "1" for e in es)]
               for k, es in sorted(fs.items(), key=lambda kv: -len(kv[1]))[:10]], f"{len(fs)} sessions ran it in full.")
    tw = [g for k, g in G.items() if k[1].startswith("test:")]
    say(f"\nWakes from a finished background test run: {sum(g['n'] for g in tw)}, ${sum(g['usd'] for g in tw):,.0f}.")

    say("\n# gh calls and rate limits\n")
    gh = [e for e in ev if e["type"] == "gh"]
    gc = grp(lambda e: e["class"], gh)
    table("gh calls by subcommand", ["call", "calls", "failed", "in background", "sessions"],
          [[k, len(es), sum(e["err"] == "1" for e in es), sum(e["bg"] == "1" for e in es), len({e["sid"] for e in es})]
           for k, es in sorted(gc.items(), key=lambda kv: -len(kv[1]))[:12]],
          f"{len(gh):,} gh calls in {len({e['sid'] for e in gh})} sessions, {sum(e['err'] == '1' for e in gh)} failed.")
    reasons = lambda es: collections.Counter(re.sub(r"\b[0-9a-f]{8}\b|(?<!Exit code )(?<!\d)\d+", "N", e.get("what") or "(no reason kept)")
                                             for e in es if e["err"] == "1").most_common(8)
    if fr := reasons(gh):
        table("Failed gh calls by reason (first line of output)", ["reason", "calls"], fr)
    rl = [e for e in ev if e["type"] == "ratelimit"]
    say(f"\nRate-limit rows: {len(rl)}, real (the call failed): {sum(e['err'] == '1' for e in rl)}"
        + "".join(f"; {e['sid']} {e['ts'][:16]} {e['class']}" for e in sorted(rl, key=lambda e: e["ts"]) if e["err"] == "1") + ".")
    gs = collections.Counter(e["sid"] for e in gh)
    table("gh calls: top sessions", ["sid", "name", "kind", "calls", "pr view", "pr checks"],
          [[k, sname(k), skind(k), n, sum(e["sid"] == k and e["class"] == "gh pr view" for e in gh),
            sum(e["sid"] == k and e["class"] == "gh pr checks" for e in gh)] for k, n in gs.most_common(8)])
    gw = G.get(("bgtask", "gh-wait"))
    if gw:
        say(f"\ngh-wait wakes: {gw['n']}, {gw['reqs']} requests, ${gw['usd']:,.0f} (${gw['usd'] / gw['n']:.2f} each).")
    f = usage_faults(d)
    if f:
        say("\nusage.tsv fault rows: " + "; ".join(f"{u['kind']} {u['feature']} {u['uses']}" for u in f) + ".")

    say("\n# Handovers\n")
    # --successor is a coordinator's handover: a task's (a quoted line in an edit script) is not one
    ho = [e for e in ev if e["type"] == "handover" and (e["class"] != "successor" or skind(e["sid"]) == "coordinator")]
    ok = [e for e in ho if e["err"] != "1"]
    say(f"{len(ho)} handover calls ({sum(e['class'] == 'escalate' for e in ho)} escalations, "
        f"{sum(e['class'] == 'successor' for e in ho)} coordinator --successor, {len(ho) - len(ok)} failed) in "
        f"{len({e['sid'] for e in ho})} sessions. Failed calls by kind: {dict(collections.Counter(skind(e['sid']) for e in ho if e['err'] == '1'))}.")
    if fr := reasons(ho):
        table("Failed handover calls by reason (first line of output)", ["reason", "calls"], fr)
    hp = collections.Counter((skind(e["sid"]), proj(sess.get(e["sid"], {}).get("project", "?"))) for e in ho)
    table("Handover calls by session kind and project", ["kind", "project", "calls"], [[*k, n] for k, n in hp.most_common()])
    mreq = collections.defaultdict(list)
    for r in main:
        mreq[r["sid"]].append(r)
    last = []
    for e in ok:   # the context the predecessor had reached when it handed over
        before = [r["ctx"] for r in mreq[e["sid"]] if r["ts"] <= e["ts"]]
        if before:
            last.append((before[-1], e))
    hb = lambda c: "< 100K (premature)" if c < 1e5 else "100-140K" if c < 1.4e5 else "140-160K" if c < 1.6e5 else "160K+"
    hk = collections.defaultdict(collections.Counter)
    for c, e in last:
        hk[skind(e["sid"])][hb(c)] += 1
    cols = ["< 100K (premature)", "100-140K", "140-160K", "160K+"]
    table("Context at the handover call, by session kind", ["kind"] + cols + ["median ctx"],
          [[k, *[c[x] for x in cols], int(med([cx for cx, e in last if skind(e["sid"]) == k]))] for k, c in sorted(hk.items())],
          f"Median over all: {int(med([c for c, _ in last])):,}. Premature ones: "
          + ", ".join(f"{e['sid']} {c // 1000}K" for c, e in sorted(last, key=lambda x: x[0])[:14] if c < 1e5) + ".")
    pk = collections.defaultdict(list)
    succ = [s for s in sess.values() if s["sup"]]
    for s in succ:
        rs = mreq[s["sid"]]
        pre = [r for r in rs if r["ts"] < s["first_edit"]] if s["first_edit"] else rs[:10]
        if pre:
            pk[s["kind"] + (", edits" if s["first_edit"] else ", never edits")].append((len(pre), sum(r["usd"] for r in pre), pre[-1]["ctx"], pre[0]["ctx"]))
    picked = sum(p[1] for ps in pk.values() for p in ps)
    table("Successors (sessions that supersede another) and their pick-up cost",
          ["kind", "successors", "median requests before the first edit", "median $ to pick up", "sum $", "median first ctx", "median ctx at the first edit"],
          [[k, len(ps), int(med([p[0] for p in ps])), med([p[1] for p in ps]), sum(p[1] for p in ps), int(med([p[3] for p in ps])),
            int(med([p[2] for p in ps]))] for k, ps in sorted(pk.items())],
          f"{len(succ)} successors, pick-up ${picked:,.0f} in all ({pct(picked, TOTAL)} of the window's $). "
          "Pick-up: a successor's requests before its first Edit or Write (none: its first 10).")
    def root(sid):   # a coordinator chain grows ~20 a week: walk to its start, stopping only at a cycle
        seen = set()
        while sid in sess and sess[sid]["sup"] and sid not in seen:
            seen.add(sid)
            sid = sess[sid]["sup"]
        return sid
    chains = collections.defaultdict(list)
    for s in succ:
        chains[root(s["sid"])].append(s["sid"])
    cl = sorted(((len(v) + 1, k) for k, v in chains.items()), reverse=True)
    say(f"\nChains through Supersedes: {len(cl)}; with 3+ sessions: {sum(n >= 3 for n, _ in cl)}; longest: "
        + ", ".join(f"{sname(k) if k in sess else sname(chains[k][0])} ({n})" for n, k in cl[:8]) + ".")
    table("Chain length", ["sessions in the chain", "chains"], sorted(collections.Counter(n for n, _ in cl).items()))

    st = [r for r in tsv(d, "start.tsv") if r.get("started", "").startswith("20")]   # the file ends with its own median row
    if st:
        num = lambda r, k: int(r.get(k) or 0)   # a start.tsv written before `injected` has none
        sc = [sum(r["usd"] for r in mreq[s["session"]][:num(s, "reqs")]) for s in st]
        busy = [r for r in st if num(r, "after_start") > 75_000]
        say(f"\nCoordinator Starts: {len(st)}, ${sum(sc):,.0f} for their Start requests (median ${med(sc):.2f}). After Start over 75K: "
            f"{len(busy)}; at or under 65K: {sum(num(r, 'after_start') <= 65_000 for r in st)}.")
        K = ("reqs", "base", "after_start", "increment", "skill", "status", "rest", "injected")
        table("Coordinator Starts by day (start.tsv)", ["day", "starts", *[f"median {k}" for k in K]],
              [[k, len(rs), *[int(med([num(r, x) for r in rs])) for x in K]] for k, rs in sorted(grp(lambda r: r["started"][:10], st).items())]
              + [["all", len(st), *[int(med([num(r, x) for r in st])) for x in K]]])
    else:
        say("\nCoordinator Starts: no start.tsv in DIR (the protocol section's `start 7 > start.tsv` writes it first).")
    print("\n".join(out))


# Report sections in order, and the scopes that have each (skills/retro/SKILL.md, Sections).
BOTH, PROJ, PLUG = {"project", "plugin"}, {"project"}, {"plugin"}
SECTIONS = {"units": BOTH, "context": BOTH, "waste": BOTH, "spend": PLUG, "feedback": BOTH, "coordinator": PROJ, "memory": PROJ,
            "protocol": PLUG, "features": PLUG, "sizing": PLUG, "app": PROJ}
OPT_IN = {"app"}   # runs only where retro.sections names it: one project is the app's


# Default section groups per scope (config retro.groups overrides a scope's): each group is one session's work.
GROUPS = {"project": {"units": ["units", "context", "coordinator"], "waste": ["waste"], "feedback": ["feedback", "memory"],
                      "app": ["app"]},
          "plugin": {"units": ["units", "context"], "waste": ["waste"], "spend": ["spend"], "protocol": ["protocol"],
                     "features": ["features"], "sizing": ["sizing"]}}


def lib(fn, warn=False):
    """Run a lib.sh shell snippet (with $1 = lib.sh) from the cwd, its stdout stripped; warn passes its stderr on."""
    import subprocess
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "lib.sh")
    return subprocess.run(["bash", "-c", '. "$1" && ' + fn, "_", path], stdout=subprocess.PIPE, stderr=None if warn else subprocess.DEVNULL,
                          text=True, timeout=30).stdout.strip()


def sections(*args):
    groups = "--groups" in args
    scope, *names = [a for a in args if a != "--groups"] or [""]
    if scope not in ("project", "plugin"):
        sys.exit("usage: retro.py sections [--groups] project|plugin [NAME…]")
    if scope == "plugin":   # plugin scope has one home, as lib.sh config retro.scope says
        pr = lib('pr=$(plugin_root) && [ "$pr" != "$(find_root)" ] && echo "$pr"')
        if pr:
            print(f"warning: plugin scope runs only from feedback.repo_dir's root ({pr}): project", file=sys.stderr)
            scope = "project"
    for n in names:
        if scope not in SECTIONS.get(n, set()):
            print(f"skipped: {n} (not a {scope} section)", file=sys.stderr)
    run = [n for n, scopes in SECTIONS.items() if scope in scopes and (n in names if names else n not in OPT_IN)]
    if not groups:
        print("\n".join(run))
        return
    # The group plan: config retro.groups' groups for the scope (else GROUPS), each narrowed to the sections this run
    # writes, empty ones dropped; the sections no group lists are the writer's (plugin feedback by default), so none is lost.
    cfg = lib("config retro.groups", warn=True)   # a bad value's warning reaches the run
    plan = (json.loads(cfg) if cfg else {}).get(scope) or GROUPS[scope]
    seen = set()
    for g, secs in plan.items():
        secs = [n for n in secs if n in run and n not in seen]
        seen.update(secs)
        if secs:
            print(f"{g}: {' '.join(secs)}")
    rest = [n for n in run if n not in seen]
    if rest:
        print(f"writer: {' '.join(rest)}")

def writer(d="", *args):
    """A split run's writer: the groups' states, the no-data headings, and the feedback drafts, filed with --file."""
    import shlex, subprocess
    if not d or (args and args[0] != "--file") or not os.path.isfile(os.path.join(d, "run.json")):
        sys.exit("usage: retro.py writer DIR [--file [K…]]  (DIR: a split run's folder, with run.json)")
    run = json.load(open(os.path.join(d, "run.json")))
    drafts = []
    for g, v in (run.get("groups") or {}).items():
        st = os.path.join(d, "sections", g + ".status")
        md = os.path.join(d, "sections", g + ".md")
        state = (open(st).read().strip().splitlines() or [""])[0] if os.path.isfile(st) else ""
        sid = (v.get("id") or "no id")[:8]
        why = (state[len("failed:"):].strip() or "the section failed and gave no reason" if state.startswith("failed")
               else "" if state.startswith("done") and os.path.isfile(md)
               else f"section session {v.get('name', g)} ({sid}) wrote no sections/{g}.md" if state.startswith("done")
               else f"section session {v.get('name', g)} ({sid}) ended without a result")
        print(f"{g}: {state or 'missing'}")
        for s in v.get("sections", []):
            if why:
                print(f"## {s.capitalize()}\nno data: {why}")
        if not why:
            for line in open(md):
                # a draft names its category first (prose that mentions feedback add doesn't); a backticked one ends there
                m = re.search(r"(?:^|[\s`/])feedback add ((?:--new |--project )*(?:bugfixes|features|refactorings) .+)", line)
                if m:
                    try:
                        a = shlex.split(m.group(1).split("`")[0] if "`" in line[:m.start(1)] else m.group(1))
                    except ValueError as e:
                        print(f"draft skipped ({g}): {e}: {clip(line.strip())}", file=sys.stderr)
                        continue
                    if a not in [x for _, x in drafts]:   # two sections drafting the same case file it once
                        drafts.append((g, a))
    for k, (g, a) in enumerate(drafts, 1):
        print(f"draft {k} ({g}): feedback add {shlex.join(a)}")
    if not args:
        return
    fb = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "orchestrating-sessions", "feedback")
    if not all(k.isdigit() and 1 <= int(k) <= len(drafts) for k in args[1:]):
        sys.exit(f"usage: retro.py writer DIR --file [K…]  (K: a draft's number, 1–{len(drafts)})")
    pick = [int(k) for k in args[1:]] or range(1, len(drafts) + 1)
    # what this run filed, so a resumed writer files nothing twice and adds no second seen date
    log = os.path.join(d, "filed.tsv")
    done = dict(l.rstrip("\n").split("\t", 1) for l in open(log) if "\t" in l) if os.path.isfile(log) else {}
    rc = 0
    for k in pick:
        a = drafts[k - 1][1]
        if shlex.join(a) in done:
            print(f"filed {k} {done[shlex.join(a)]} (already)")
            continue
        p = subprocess.run([fb, "add", *a], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        path = p.stdout.strip() if p.returncode == 0 else ""
        if p.returncode == 3:
            # a similar open case: the same one only when its title is the draft's; else the writer decides
            title = [x for x in a if x not in ("--new", "--project")][1]
            sim = re.findall(r"^\s+(.+\.md) — (.*)$", p.stdout, re.M)
            same = [f for f, t in sim if t.strip() == title]
            if not same:
                print(f"similar {k}: {'; '.join(f for f, _ in sim)}"
                      " (the same case: feedback seen FILE; a new one: feedback add --new …)")
                continue
            if subprocess.run([fb, "seen", same[0]]).returncode == 0:
                path = same[0]
                print(f"seen {k} {path}")
        elif path:
            print(f"filed {k} {path}")
        if path:
            with open(log, "a") as f:
                f.write(f"{shlex.join(a)}\t{path}\n")
        else:
            print(f"failed {k}: {clip(p.stdout.strip())}"); rc = 1
    sys.exit(rc)


APP_SCHEMA = 1   # the newest hello.schema app() reads
APP_PAGE = ("tab", "act", "visit", "card", "notify", "rage", "dead", "abandon", "err", "slow", "lost", "copy")  # kinds the page sends
APP_UNDO = {frozenset(p) for p in (("open", "close"), ("approve", "undo"), ("deny", "undo"), ("pause", "resume"), ("fold", "unfold"),
                                   ("expand", "collapse"), ("show", "hide"), ("pin", "unpin"), ("start", "stop"))}


def app(*args):
    """How the user uses the coordinator app, from its own files (the usage text says which): a `#KIND` header, then that
    kind's rows. Yours are the login's (`user`, unless the tab reported automation) and a scratch server's (`anon`: it has
    no login); an agent's stand in their own column. Prints names, counts and times, never recorded text: a value that
    isn't shaped like a name prints as `?`."""
    pos, opt, it = [], {}, iter(args)
    for x in it:
        if x in ("--state", "--since-rel"):
            opt[x] = next(it, "")
        else:
            pos.append(x)
    if "" in opt.values() or len(pos) > 1 or not re.fullmatch(r"\d+(\.\d+)?", (pos or ["7"])[0]):
        sys.exit("usage: retro.py app [days=7] [--state DIR] [--since-rel SHA]")
    window((pos or [7])[0])
    lo, hi, since = CUT * 1000, END * 1000, opt.get("--since-rel")
    default = f"{HOME}/.local/state/hivemind"
    state = os.path.abspath(os.path.expanduser(opt.get("--state") or os.environ.get("HIVEMIND_STATE") or default))
    scratch = state != default   # a server on another state folder keeps its day files there; its replies only when set so (dev/fake.ts)
    folder, dec = os.path.join(state if scratch else STATE, "app"), os.path.join(state, "decisions.jsonl")

    num = lambda v: v if isinstance(v, (int, float)) and not isinstance(v, bool) else None
    name = lambda v: v if isinstance(v, str) and re.fullmatch(r"[\w./:@-]{1,80}", v) else "?"
    path = lambda v: re.sub(r"\s+", " ", v)[:200] if isinstance(v, str) else "?"   # an element's CSS path
    day = lambda t: time.strftime("%Y-%m-%d", time.gmtime(t / 1000))
    mid = lambda xs, per=1: f"{med(xs) / per:.0f}" if xs else "-"
    p90 = lambda xs, per=1: f"{sorted(xs)[min(len(xs) - 1, int(0.9 * len(xs)))] / per:.0f}" if xs else "-"
    note = lambda *a: print(*a, file=sys.stderr)

    def ms(s):
        try:
            return P(s).timestamp() * 1000
        except (ValueError, AttributeError, TypeError):
            return None

    def table(head, rows):
        if rows:
            print("#" + "\t".join(head.split()))
            for r in rows:
                print("\t".join(map(str, (head.split()[0], *r))))

    files = sorted(f for f in glob.glob(f"{glob.escape(folder)}/*.jsonl") if re.fullmatch(r"\d{4}-\d\d-\d\d\.jsonl", os.path.basename(f)))
    size = lambda fs: f"{sum(map(os.path.getsize, fs)) / 1e6:.2f} MB"
    note(f"size: day files {size(files) if files else 'none'} ({len(files)} in {folder}), decisions.jsonl {size([dec]) if os.path.exists(dec) else 'none'}")

    # every row up to the window's end: the ones before it say which release ran, whether recording was paused, and since when
    rows = sorted((o for f in files for _, o in lines(f) if isinstance(o, dict) and num(o.get("t")) is not None and o["t"] <= hi),
                  key=lambda o: o["t"])
    hellos = [o for o in rows if o.get("k") == "hello"]
    # the releases that ran in the window; an older stretch on a newer schema is only passed over
    schema = max((num(h.get("schema")) or 0 for h in hellos[max(0, bisect.bisect_right([h["t"] for h in hellos], lo) - 1):]), default=0)
    why = (f"journal schema {schema} (this retro.py reads {APP_SCHEMA})" if schema > APP_SCHEMA else
           f"no day files in {folder} (telemetry off, or an app older than them)" if not files else
           "" if rows else "the day files have no row by the window's end")
    kept, reads = [], True
    for o in [] if why else rows:
        reads = (num(o.get("schema")) or 0) <= APP_SCHEMA if o.get("k") == "hello" else reads
        kept += [o] if reads else []
    rows, hellos = kept, [o for o in kept if o.get("k") == "hello"]
    old = set()   # with --since-rel: the releases before it, which a rollback runs again
    if since:
        i = next((i for i, h in enumerate(hellos) if name(h.get("rel")) != "?" and (h["rel"].startswith(since) or since.startswith(h["rel"]))), None)
        if i is None:   # no "after" to print, the cards' either
            note(f"unmeasured: {why or f'no hello from release {since} by the end of the window'}")
            sys.exit(2)
        old = {name(h.get("rel")) for h in hellos[:i]} - {name(hellos[i]["rel"])}
        lo = max(lo, hellos[i]["t"])
    began = [h["t"] for h in hellos]
    rel_at = lambda t: name(hellos[i - 1].get("rel")) if (i := bisect.bisect_right(began, t)) else "?"
    rel_of = lambda o: name(o["rel"]) if "rel" in o else rel_at(o["t"])
    inside = lambda t: t is not None and lo <= t <= hi and rel_at(t) not in old
    live = [o for o in rows if o["t"] >= lo and rel_of(o) not in old]

    pauses, at = [], None
    for o in rows + [{"k": "resume", "t": hi}]:
        if o.get("k") == "pause" and at is None:
            at = o["t"]
        elif o.get("k") == "resume" and at is not None:
            pauses, at = pauses + [(at, o["t"])], None
    paused_in = lambda a, b: sum(max(0, min(b, y) - max(a, x)) for x, y in pauses)
    paused = paused_in(lo, hi)
    if not why and paused and paused >= hi - lo:
        why, live = "recording was paused for the whole window", []
    elif not why and not live:
        why = "no row in the window (the app was off, or telemetry was)"

    user = lambda o: o.get("actor") == "anon" or o.get("actor") == "user" and o.get("auto") is not True
    of = lambda k, who=user: [o for o in live if o.get("k") == k and who(o)]
    agent = lambda o: not user(o)
    page = any(o.get("k") in APP_PAGE for o in live)
    visits, acts = of("visit"), of("act")
    names = lambda o, k: {name(x) for x in o[k]} if isinstance(o.get(k), list) else set()

    # act: what was on screen and what was used
    shown, used = (collections.Counter(n for v in visits for n in names(v, k)) for k in ("shown", "used"))
    mine, theirs = (collections.Counter(name(o.get("act")) for o in of("act", who)) for who in (user, agent))
    keys = collections.Counter(name(o.get("act")) for o in acts if o.get("via") == "key")
    have = next((names(h, "acts") for h in reversed(hellos) if h.get("acts")), set())
    # unshown: only a control every release of the window had, so a new one isn't called hidden
    ran_in = hellos[max(0, bisect.bisect_right(began, lo) - 1):]
    always = set.intersection(*(names(h, "acts") for h in ran_in)) if ran_in else set()
    # never and unshown need 30 unbroken days of page rows
    whole = (hi - lo >= 30 * 864e5 - 1000 and not paused and any(o["t"] <= lo for o in rows if o.get("k") in APP_PAGE)
             and not any(o.get("k") == "deleted" and o["t"] >= lo for o in rows))
    flag = lambda n: ("" if not whole or mine[n] or used[n] else "never" if shown[n] >= 10 else
                      "unshown" if n in always and not shown[n] else "")
    if page:
        table("act control shown_visits used_visits user agent key_pct flag",
              [(n, shown[n], used[n], mine[n], theirs[n], f"{100 * keys[n] / mine[n]:.0f}" if mine[n] else "-", flag(n))
               for n in sorted({*shown, *used, *mine, *theirs, *have}, key=lambda n: (-mine[n], -shown[n], n))])

    # view: time per view; a bounce is a visit under 3 s between two visits to one other place
    by_view, bounces, tabs = collections.defaultdict(list), collections.Counter(), collections.defaultdict(list)
    for v in visits:
        by_view[name(v.get("view"))].append(num(v.get("ms")) or 0)
        tabs[str(v.get("tab"))].append(v)
    place = lambda v: (v.get("view"), v.get("role"))
    for vs in tabs.values():
        for a, b, c in zip(vs, vs[1:], vs[2:]):
            if (num(b.get("ms")) or 0) < 3000 and place(a) == place(c) != place(b):
                bounces[name(b.get("view"))] += 1
    table("view view visits attended_min median_s bounces",
          [(n, len(xs), f"{sum(xs) / 6e4:.1f}", mid(xs, 1000), bounces[n]) for n, xs in sorted(by_view.items(), key=lambda kv: -sum(kv[1]))])

    # card: decisions.jsonl's answers; the page's steps split a wait into noticing and deciding
    step = {}
    for o in rows:
        if o.get("k") == "card" and user(o):
            step.setdefault((str(o.get("id")), o.get("step") if isinstance(o.get("step"), str) else ""), o["t"])
    cards, first = [], None
    for _, o in lines(dec) if os.path.exists(dec) else []:
        t = ms(o.get("at")) if isinstance(o, dict) else None
        first = first or t
        if inside(t):
            asked = ms(o.get("asked")) if o.get("actor") != "agent" else None   # none: a stop or an abort closed it
            cards.append(("question" if o.get("tool") in ("AskUserQuestion", "ask_user", "send") else "permission", asked, t, str(o.get("id")), o.get("allow") is True))
    out = []
    for kind in ["all", *sorted({c[0] for c in cards})] if cards else []:
        cs = [c for c in cards if kind in ("all", c[0])]
        ans = [c for c in cs if c[1] is not None]
        wait = [t - asked for _, asked, t, _, _ in ans]
        seen = [(asked, s, t) for _, asked, t, i, _ in ans if (s := step.get((i, "seen"))) and asked <= s <= t]
        steps = [sum((c[3], k) in step for c in ans) if page else "-" for k in ("open", "expand", "undo")]
        out.append((kind, len(ans), sum(c[4] for c in ans), mid(wait, 1000), p90(wait, 1000), sum(w > 3e5 for w in wait), len(cs) - len(ans),
                    len(seen) if page else "-", mid([s - a for a, s, _ in seen], 1000), mid([t - s for _, s, t in seen], 1000), *steps))
    table("card kind answered allowed wait_median_s wait_p90_s over_5min closed seen asked_seen_median_s seen_answer_median_s opened expanded undone", out)

    # unread: how long a role's finished turn waited for you
    un = collections.defaultdict(list)
    for o in of("unread"):
        un[name(o.get("kind"))].append((num(o.get("waited_ms")) or 0, o.get("how")))
    table("unread kind n median_min p90_min opened answered",
          [(k, len(xs), mid([w for w, _ in xs], 6e4), p90([w for w, _ in xs], 6e4), *(sum(h == how for _, h in xs) for how in ("opened", "answered")))
           for k, xs in sorted(un.items())])

    # friction: the page's signals and the refused requests, then what follows from the order of the controls used
    fr = collections.defaultdict(lambda: [0, 0, []])   # (what, name, note): yours, an agent's, ms

    def add(what, nm, extra="", o=None, wait=None):
        r = fr[(what, nm, extra)]
        r[1 if o and (what == "refused" or agent(o)) else 0] += 1
        r[2] += [wait] if wait is not None else []
    for o in live:
        k, act, wait = o.get("k"), name(o.get("act") or o.get("action")), num(o.get("ms"))
        if k == "rage":
            add(k, act if o.get("act") else path(o.get("path")), o=o)
        elif k == "dead":
            add(k, path(o.get("path")), "unkeyed" if o.get("moved") is True else "", o)
        elif k in ("abandon", "copy"):   # len is a bucket: its numbers only
            add(k, name(o.get("what") or o.get("region")), "len " + "-".join(re.findall(r"\d+", str(o.get("len")))[:2]), o)
        elif k == "err":
            add(k, f"{name(o.get('what'))} {act if o.get('action') else name(o.get('at'))}", name(str(o["status"])) if o.get("status") else "", o)
        elif k == "slow":
            add(k, f"{name(o.get('what'))} {act}", "", o, wait)
        elif k == "lost":
            add(k, "stream", "", o, wait)
        elif k == "notify":
            add(k, "notification", "clicked" if o.get("clicked") is True else "", o, wait)
        elif k == "refused":
            add(k, act, name(o["as"]) if o.get("as") else "", o)
    pairs, tabs = collections.Counter(), collections.defaultdict(list)
    for o in acts:
        tabs[str(o.get("tab"))].append((name(o.get("act")), o["t"]))
    for xs in tabs.values():
        for (a, t0), (b, t1) in zip(xs, xs[1:]):
            pairs[(a, b)] += a != b
            (thing, _, verb), (thing2, _, verb2) = a.rpartition("."), b.rpartition(".")
            if thing == thing2 and frozenset((verb, verb2)) in APP_UNDO and t1 - t0 <= 5000:
                add("undo-pair", f"{a} > {b}", wait=t1 - t0)
    # the Update button's lag: from its first visit on screen, before the window too, to the end of the visit that used it.
    # A new release ends an offer; a visit open across that start still belongs to the offer before it
    offered = before = rel = None
    changed = 0
    for o in rows:
        if o.get("k") == "hello" and name(o.get("rel")) != rel:
            before, offered, changed, rel = offered, None, o["t"], name(o.get("rel"))
        elif o.get("k") == "visit" and user(o) and "top.update" in names(o, "shown") | names(o, "used"):
            start = o["t"] - (num(o.get("ms")) or 0)
            if start < changed:
                first_on = before or start
            else:
                first_on = offered = offered or start
            if "top.update" in names(o, "used"):
                if o["t"] >= lo and rel_of(o) not in old:
                    add("update-lag", "top.update", wait=o["t"] - first_on)
                offered = before = None
    for (a, b), n in pairs.most_common(10):
        if n >= 5:   # fewer is chance
            fr[("pair", f"{a} > {b}", "")][0] = n
    table("friction what name user agent median_ms note",
          [(k, n, u, g, mid(xs), extra) for (k, n, extra), (u, g, xs) in sorted(fr.items(), key=lambda kv: (kv[0][0], -kv[1][0] - kv[1][1], kv[0][1:]))])

    calls = collections.defaultdict(list)
    for o in live:
        if o.get("k") == "api":
            calls[name(o.get("action"))].append(o)
    table("api action user agent failed median_ms p90_ms",
          [(n, sum(map(user, xs)), sum(map(agent, xs)), sum(o.get("ok") is False for o in xs),
            *(f([w for o in xs if (w := num(o.get("ms"))) is not None]) for f in (mid, p90))) for n, xs in sorted(calls.items(), key=lambda kv: -len(kv[1]))])

    # release: each one's share of the window less the pauses, with the two guards (server errors a day, page errors a visit)
    ran, whys = collections.Counter(), collections.defaultdict(collections.Counter)
    for h, end in zip(hellos, began[1:] + [hi]):
        rel = name(h.get("rel"))
        if rel not in old and end > lo and live:
            ran[rel] += (end - max(h["t"], lo) - paused_in(max(h["t"], lo), end)) / 864e5
            if h["t"] >= lo:
                whys[rel][name(h.get("why"))] += 1
    count = lambda xs: collections.Counter(map(rel_of, xs))
    errs, perrs, seen_by = count(o for o in live if o.get("k") == "error"), count(of("err")), count(visits)
    table("release rel first starts why days errors errors_per_day visits page_errors page_errors_per_visit",
          [(r, day(next(h["t"] for h in hellos if name(h.get("rel")) == r)), sum(whys[r].values()), ",".join(f"{w} {n}" for w, n in whys[r].items()) or "-",
            f"{d:.2f}", errs[r], f"{errs[r] / d:.2f}" if d else "-", seen_by[r] if page else "-", perrs[r] if page else "-",
            f"{perrs[r] / seen_by[r]:.2f}" if seen_by[r] else "-") for r, d in ran.items()])

    if ran:   # a release that ran again after a rollback keeps its earlier row, so the last row may not be the running one
        note(f"running: {name(hellos[-1].get('rel'))} at the window's end")

    # feedback: where each entry points, never its words or the element's
    fb, notes = [], glob.glob(f"{glob.escape(state)}/replies/ui-feedback.md" if scratch else f"{glob.escape(STATE)}/projects/*/replies/ui-feedback.md")
    if os.environ.get("HIVEMIND_REPLIES") and "--state" not in opt:
        notes += [f for f in [os.path.join(os.environ["HIVEMIND_REPLIES"], "ui-feedback.md")] if os.path.isfile(f)]
    for f in {os.path.realpath(f) for f in notes}:
        for line in open(f, errors="replace"):
            m = re.match(r"## (\S+) · (.*?) · `([^`]*)`", line)   # [project ·] view · role · `path` "its text"
            if m and inside(ms(m[1])):
                *project, view, role = ["-", *m[2].split(" · ")][-3:]
                fb.append((m[1][:16], name((project or ["-"])[0]), name(view), "-" if role == "no session" else name(role), path(m[3])))
    table("feedback time project view role path", sorted(fb))

    if not os.path.exists(dec):
        note("not measured: card (no decisions.jsonl)")
    elif first and first > lo:
        note(f"partial: decisions.jsonl starts {day(first)}, inside the window")
    if not notes:
        note("feedback: no ui-feedback.md" + (f" in {state}/replies" if scratch else ""))
    if why:
        note(f"unmeasured: {why}: no act, view, unread, friction, api or release rows")
        sys.exit(2)
    if rows[0]["t"] > lo:
        note(f"partial: the day files start {day(rows[0]['t'])}, inside the window")
    if paused:
        note(f"partial: recording was paused for {paused / 36e5:.1f} h of the window")
    if n := sum(o.get("k") == "deleted" for o in live):
        note(f"partial: recorded rows were deleted {n} times")
    if not page:
        note("not measured: act, view and the page's friction (no page rows in the window)")
    elif (t := next(o["t"] for o in rows if o.get("k") in APP_PAGE)) > max(lo, rows[0]["t"]):
        note(f"partial: the page's rows start {day(t)}, inside the window")
    who = collections.Counter(name(o.get("actor")) for o in live if "actor" in o)
    note(f"rows {len(live)} ({', '.join(f'{k} {n}' for k, n in sorted(who.items())) or 'no actor'}), visits {len(visits)}, "
         f"attended {sum(num(v.get('ms')) or 0 for v in visits) / 6e4:.0f} min, cards {len(cards)}, feedback {len(fb)}")


CMDS = {"sessions": sessions, "events": events, "context": context, "units": units, "waits": waits, "tools": tools, "bgtasks": bgtasks, "replies": replies,
        "triggers": triggers, "usage": usage, "chunks": chunks, "kinds": kinds, "marks": marks, "trial": trial, "splits": splits, "handoff": handoff, "start": start, "loads": loads, "reads": reads, "search": search,
        "sections": sections, "writer": writer, "cases": cases, "html": md2html, "waste": waste, "merges": merges, "spend": spend, "injections": injections, "app": app}

if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--until"] and len(a) > 1:
        END = datetime.fromisoformat(a[1].rstrip("Z")).replace(tzinfo=timezone.utc).timestamp(); a = a[2:]
    if "--project" in a:
        i = a.index("--project")
        if i + 1 >= len(a):
            sys.exit("--project needs a ROOT path or a regex")
        PROJECT_ARG = a[i + 1]
        PROJECT = project_filter(a[i + 1])
        PROJECT_ROOT = project_root_filter(a[i + 1])
        if a[i + 1][:1] in "/~.":
            ROOT = os.path.expanduser(a[i + 1])
        a = a[:i] + a[i + 2:]
    if a[:1] in (["kinds"], ["merges"]) and "--json" in a:
        JSON = True; a.remove("--json")
    if not a or a[0] not in CMDS:
        sys.exit(__doc__)
    CMDS[a[0]](*a[1:])
