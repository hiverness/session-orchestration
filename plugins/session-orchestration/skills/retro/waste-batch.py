#!/usr/bin/env python3 -I
"""Waste classification of Claude Code transcripts by the Message Batches API (50% off list rates): a model reads each
session's scrubbed timeline and names its re-reviews, stalls, rework and wasted turns, and whether retro.py's counts
already catch them. Reads transcripts as retro.py does (each projects/ tree once).

usage: python3 -I waste-batch.py CMD DIR [args]
  build DIR [days=30] [--project ROOT|RX] [--min N] [--no-deny]   the dry run: one scrubbed timeline per session (N+
                       requests, default 5; headless test sessions left out) into DIR/requests.jsonl, the local index
                       into DIR/sessions.tsv (never sent); prints sessions, skipped, tokens and $ per model at batch
                       rates, and the first excerpt. No deny pattern: it stops, unless --no-deny
  send DIR [--model M] [--limit N]   POSTs the requests not sent yet, or whose result errored or expired (the first
                       N), as one batch (default model claude-sonnet-5-5); DIR/batches.tsv and DIR/sent.tsv record it
  fetch DIR            each batch's state; an ended one's results into DIR/results-<id>.jsonl
  report DIR           Markdown: findings by type, by heuristic coverage, the costliest sessions, the batch's own cost
send and fetch need an API key (never printed): ${XDG_CONFIG_HOME:-~/.config}/anthropic/batch-api-key, else
ANTHROPIC_API_KEY. Only requests.jsonl's excerpts leave the machine.
Scrubbed before they're written: retro.py's mask (emails, credentials, keys, long opaque strings, home as ~), the
scrub-check deny pattern (${XDG_CONFIG_HOME:-~/.config}/scrub-deny, or $SCRUB_DENY), the login, hostname and git name.
"""
import collections, glob, json, os, re, socket, subprocess, sys, urllib.error, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import retro  # noqa: E402

API = "https://api.anthropic.com/v1/messages/batches"
MAX_CHARS = 48000   # an excerpt's cap (~12K tokens); a longer one keeps its head and tail
CHARS_PER_TOKEN = 2.4   # shortcut: a char estimate (5 sessions' real input was 1.48x chars/3.5), not the tokenizer
OUT_TOKENS = 800    # estimated output per session, for the dry run's $

SYSTEM = """You audit one Claude Code session for waste: model requests and wall-clock time that moved no work forward.
The user runs many sessions in parallel (task sessions reporting to a coordinator session, reviewers, background
sessions). You get a timeline of one session, scrubbed: <masked>, <email>, <private> and ~ stand for removed text.

Timeline rows: +MINUTES since start, then a tag. U the user's prompt, X a message from another session, ! a shell
command the user ran, A the model's text, T a tool call (Edit shows -old +new snippets), R! a failed tool result,
D a call the permission system denied (its reason), N a background task's notice, E an API error, W a scheduled wake,
C a context compaction. "xN" means the same row N times in a row. A row "... K rows cut ..." marks a cut middle.

Waste types:
- re_review: a review (/code-review, a reviewer session, a review round) run again on a change that hadn't materially
  changed, or more rounds than the change needed.
- stall: progress stopped while work remained: left idle after an API error, rate limit or auth failure; waiting on
  something that never came; a watcher or poll that ended with no outcome; ended without its report. Not a stall:
  waiting on the user's answer to a question the session needed answered, or the user being away; count only the
  minutes the session, not the user, held the work up.
- rework: work done and then undone or redone: an edit reverted, the same fix tried again, a file rewritten, an
  approach dropped after real work, a commit or PR redone.
- wasted_turns: turns that produced nothing: repeated failing calls, a retry of a denied command, re-reading what was
  already read, polling, asking the user what a lookup answers, a turn spent announcing the next step.
- other: waste that fits none of these; name it in label.

retro.py already counts (heuristic "counted"): permission denials and a retry of the same command within 5 minutes;
`! cmd` handoffs to the user; admitted mistakes ("my mistake", "I was wrong"); background tasks that never sent a
notice; task sessions idle 6 h+ that wrote no report; tool calls whose result took 5+ minutes; compactions, context
size, requests over 200K context; an Edit or Write refused because the file wasn't read yet, with the Read and the
repeated edit after it; a self-handover (`swarm session handover --self`) before the session's first Edit or Write. "countable": a new simple count or regex over the transcript would catch it.
"judgment": only reading the session finds it.

Report only waste the timeline shows; a session with none gets an empty findings list. Estimate turns as model
requests (the header gives the session's total) and minutes as wall-clock time lost. Answer with the report's JSON."""

# The answer's shape, by structured output: Sonnet 5.5 refuses a forced tool_choice ("tool" or "any").
SCHEMA = {"type": "object", "additionalProperties": False, "required": ["outcome", "waste_share", "findings"], "properties": {
        "outcome": {"type": "string", "enum": ["done", "partial", "abandoned", "unclear"],
                    "description": "how the session's own task ended"},
        "waste_share": {"type": "number", "description": "0-1: the share of its requests that were waste"},
        "findings": {"type": "array", "items": {
            "type": "object", "additionalProperties": False,
            "required": ["type", "label", "turns", "minutes", "evidence", "cause", "heuristic", "fix"],
            "properties": {
                "type": {"type": "string", "enum": ["re_review", "stall", "rework", "wasted_turns", "other"]},
                "label": {"type": "string", "description": "3-6 words naming the pattern, e.g. 'retry after denial'"},
                "turns": {"type": "integer", "description": "requests wasted, estimated"},
                "minutes": {"type": "integer", "description": "wall-clock minutes lost, estimated"},
                "evidence": {"type": "string", "description": "timeline offsets and at most 25 quoted words"},
                "cause": {"type": "string", "description": "one line: why it happened"},
                "heuristic": {"type": "string", "enum": ["counted", "countable", "judgment"]},
                "fix": {"type": "string", "description": "one line: the doc, hook, script or habit change that prevents it"}}}}}}


def private(no_deny=False):
    """The extra scrub: the login, hostname and git name, then scrub-check's deny pattern, as one regex (None: nothing).
    The exact names go first: a deny word inside the login would leave the login's rest. No deny pattern: exits,
    unless NO_DENY (names it would list would be sent as they are)."""
    git = subprocess.run(["git", "config", "user.name"], capture_output=True, text=True).stdout.strip()
    pats = [re.escape(w) for w in sorted({os.environ.get("USER", ""), socket.gethostname().split(".")[0], git}, key=len, reverse=True)
            if len(w) >= 3]
    p = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "scrub-deny")
    deny = os.environ.get("SCRUB_DENY") or (next((l.strip() for l in open(p, errors="replace")
                                                  if l.strip() and not l.startswith("#")), "") if os.path.isfile(p) else "")
    if deny:   # an ERE, as scrub-check's grep -E reads it: its classes and word edges in Python's terms
        for c, py in retro.POSIX.items():
            deny = deny.replace(c, py)
        if m := re.search(r"\[:\w*:\]", deny):   # Python would read it as a literal set: the scrub would fail open
            sys.exit(f"the deny pattern's {m[0]} has no Python form here: SCRUB_DENY or {p}")
        pats.append("(?:" + re.sub(r"\\[<>]", r"\\b", deny) + ")")
    elif not no_deny:
        sys.exit(f"no deny pattern (the names to keep private): set SCRUB_DENY or write one ERE line to {p}, "
                 "or build with --no-deny")
    try:
        return re.compile("|".join(pats), re.I) if pats else None
    except re.error as e:
        sys.exit(f"the deny pattern isn't one Python reads ({e}): SCRUB_DENY or {p}")


PRIVATE = None
HOLD = None   # waste-monthly.py's test: HOLD(transcript, excerpt) says why a session stays back, "" when it may go
PEM = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)")
B64 = re.compile(r"(?<![\w+/])(?=[A-Za-z0-9+/]*\d)(?=[A-Za-z0-9+/]*[a-z])(?=[A-Za-z0-9+/]*[A-Z])[A-Za-z0-9+/]{40,}={0,2}")


def cut_at(s, n):
    """retro.clip with a cut marked: waste-monthly.py must know a path's clipped end from a whole one."""
    c = retro.clip(s, n + 1)
    return c if len(c) <= n else c[:n - 1] + "…"


def clean(s):
    """S masked: PEM blocks, the home, base64 runs, retro.mask, the private pattern (bug-batch.py's too)."""
    s = PEM.sub("<masked>", s)
    s = re.sub(re.escape(retro.HOME) + r"(?![\w.-])", "~", s)   # before B64: a long home (e.g. macOS $TMPDIR) can read as base64
    s = s.replace(re.sub(r"[^A-Za-z0-9]", "-", retro.HOME), "~")   # the home as Claude Code names its folders
    s = retro.mask(B64.sub("<masked>", s))
    if PRIVATE:
        s = PRIVATE.sub("<private>", s)
    return s


def scrub(s, n):
    """S masked (clean), whitespace-collapsed, clipped to N."""
    s, cap = str(s), max(4 * n, 2000)
    if len(s) > cap:   # the token the cap splits could be a key's head, too short left for a mask to know it: dropped
        s = re.sub(r"\S+$", "", s[:cap])
    return cut_at(clean(s), n)


def call(b):
    """A tool_use block as one short label."""
    nm, i = b.get("name", "?"), b.get("input") or {}
    if nm == "Bash":
        a = i.get("command", "")
    elif nm in ("Edit", "MultiEdit"):
        es = i.get("edits") if nm == "MultiEdit" and isinstance(i.get("edits"), list) else [i]
        e = es[0] if es and isinstance(es[0], dict) else {}
        a = f'{i.get("file_path", "")} -"{scrub(e.get("old_string", ""), 60)}" +"{scrub(e.get("new_string", ""), 60)}"' \
            + (f" (+{len(es) - 1} edits)" if len(es) > 1 else "")
    elif "file_path" in i or "path" in i:
        a = " ".join(str(x) for x in (i.get("pattern"), i.get("file_path") or i.get("path")) if x)
    elif nm == "Skill":
        a = f'{i.get("skill", "")} {i.get("args", "")}'
    elif "to" in i or "message" in i:
        a = f'to={i.get("to", "")} {i.get("message") or i.get("report") or ""}'
    else:
        a = json.dumps(i, ensure_ascii=False)   # escaped, a non-Latin name would pass the private pattern
    return f"{nm}: {a}"


def excerpt(f):
    """(header facts, timeline rows) of one transcript inside the window."""
    rows, uses, reqs = [], {}, set()
    name = title = ""
    t0 = t1 = None
    cost = comp = 0
    dicts = lambda c: [b for b in c if isinstance(b, dict)] if isinstance(c, list) else []

    def row(ts, tag, text, n=200):
        nonlocal t0
        t0 = t0 or ts
        rows.append((ts, tag, scrub(text, n)))
    for _, o in retro.lines(f):
        if not isinstance(o, dict):
            continue
        ts = o.get("timestamp") or ""
        if retro.out_of(ts) or o.get("isSidechain"):
            continue
        t1 = ts or t1
        t = o.get("type")
        if t == "agent-name":
            name = o.get("agentName") or name
        elif t in ("custom-title", "ai-title"):
            title = o.get("customTitle") or o.get("aiTitle") or title
        elif t == "system" and o.get("subtype") == "compact_boundary":
            comp += 1
            row(ts, "C", "compacted")
        elif t == "system" and o.get("subtype") == "scheduled_task_fire":
            row(ts, "W", o.get("content", ""), 120)
        elif t == "assistant":
            m = o.get("message") or {}
            c = dicts(m.get("content"))
            if o.get("isApiErrorMessage"):
                row(ts, "E", f'{o.get("error") or "api error"}: ' + " ".join(b.get("text", "") for b in c if b.get("type") == "text"), 160)
                continue
            rid = o.get("requestId")
            if rid and rid not in reqs:
                reqs.add(rid)
                cost += retro.req_usd(m.get("usage") or {}, m.get("model"))
            for b in c:
                if b.get("type") == "text" and b.get("text", "").strip():
                    row(ts, "A", b["text"], 220)
                elif b.get("type") == "tool_use":
                    uses[b.get("id")] = scrub(call(b), 200)   # scrubbed whole: a D or R! row clips it to 60
                    row(ts, "T", uses[b.get("id")], 200)
        elif t == "user":
            m = o.get("message") or {}
            c = m.get("content")
            blocks = dicts(c)
            pd = o.get("permissionDecision") or {}
            for b in blocks:
                if b.get("type") != "tool_result":
                    continue
                rc = b.get("content")
                rc = rc if isinstance(rc, str) else " ".join(x.get("text", "") for x in rc or [] if isinstance(x, dict))
                label = cut_at(uses.get(b.get("tool_use_id"), "?"), 60)
                if pd.get("decision") == "reject":
                    row(ts, "D", f"{label} -> {rc}", 200)
                elif b.get("is_error"):
                    row(ts, "R!", f"{label} -> {rc.strip()}", 160)
            txt = c if isinstance(c, str) else " ".join(b.get("text", "") for b in blocks if b.get("type") == "text")
            k = retro.said(o, txt)
            if "<task-notification>" in txt:
                row(ts, "N", re.sub(r"<[^>]+>", " ", txt), 160)
            elif k == "xmsg":
                row(ts, "X", txt, 300)
            elif k == "ran":
                row(ts, "!", " ".join(retro.RAN.findall(txt)), 160)
            elif k == "human":
                row(ts, "U", txt, 400)
    return dict(name=name or title, reqs=len(reqs), usd=cost, comp=comp, t0=t0, t1=t1), rows


def mins(a, b):
    return int((retro.P(b) - retro.P(a)).total_seconds() // 60) if a and b else 0


def timeline(h, rows, proj):
    """The excerpt's text: a header, then rows (repeats folded, the middle cut past MAX_CHARS)."""
    out = []
    for ts, tag, text in rows:
        line = f"{tag} {text}"
        if out and out[-1][1] == line:
            out[-1][2] += 1
        else:
            out.append([mins(h["t0"], ts), line, 1])
    body = [f"+{m} {line}" + (f" x{n}" if n > 1 else "") for m, line, n in out]
    size = sum(len(x) + 1 for x in body)
    cut = 0
    if size > MAX_CHARS:   # keep 40% head, 60% tail: a stall shows at the end
        head, tail, acc = [], [], 0
        for x in body:
            if acc + len(x) > MAX_CHARS * 0.4:
                break
            head.append(x); acc += len(x) + 1
        acc = 0
        for x in reversed(body[len(head):]):
            if acc + len(x) > MAX_CHARS * 0.6:
                break
            tail.insert(0, x); acc += len(x) + 1
        cut = len(body) - len(head) - len(tail)
        body = head + [f"... {cut} rows cut ..."] + tail
    hdr = (f"Session: {scrub(h['name'] or 'unnamed', 80)} · project {scrub(proj, 80)} · started {(h['t0'] or '')[:16]} UTC"
           f" · {mins(h['t0'], h['t1'])} min · {h['reqs']} requests · {h['comp']} compactions · ${h['usd']:.2f}\n"
           f"Last activity: +{mins(h['t0'], h['t1'])}\n")
    return hdr + "\n".join(body), cut


def build(d, days="30", *opts):
    global PRIVATE
    if str(days).startswith("--"):
        days, opts = "30", (days,) + opts
    a = list(opts)
    if "--project" in a:
        i = a.index("--project")
        retro.PROJECT = retro.project_filter(a[i + 1])
        del a[i:i + 2]
    least = int(a[a.index("--min") + 1]) if "--min" in a else 5
    PRIVATE = private("--no-deny" in a)
    retro.window(days)
    os.makedirs(d, exist_ok=True)
    home_enc = re.sub(r"[^A-Za-z0-9]", "-", retro.HOME) + "-"
    skip, items, seen = collections.Counter(), [], set()
    for f in retro.transcripts():
        if os.path.basename(f) in seen:   # a copy in a second tree: the API refuses a batch with a repeated custom_id
            skip["copies"] += 1
            continue
        seen.add(os.path.basename(f))
        if retro.headless(f):
            skip["headless (-p, dontAsk)"] += 1
            continue
        h, rows = excerpt(f)
        if h["reqs"] < least:
            skip[f"under {least} requests"] += 1
            continue
        proj = os.path.basename(os.path.dirname(f)).replace(home_enc, "")
        text, cut = timeline(h, rows, proj)
        if HOLD and (why := HOLD(f, text)):
            skip[why] += 1
            continue
        items.append((h["t0"] or "", os.path.basename(f)[:-6], proj, h, text, cut))
    items.sort(key=lambda x: x[:2])
    with open(os.path.join(d, "requests.jsonl"), "w") as rq, open(os.path.join(d, "sessions.tsv"), "w") as ix:
        ix.write("custom_id\tproject\tname\tstart\trequests\tusd\tchars\tcut_rows\n")
        for t0, sid, proj, h, text, cut in items:
            rq.write(json.dumps({"custom_id": sid, "params": {
                "max_tokens": 4000, "system": SYSTEM, "output_config": {"format": {"type": "json_schema", "schema": SCHEMA}},
                "messages": [{"role": "user", "content": text}]}}) + "\n")
            ix.write("\t".join(map(str, [sid, proj[-60:], retro.clip(h["name"], 60).replace("\t", " "), t0[:16], h["reqs"],
                                          round(h["usd"], 2), len(text), cut])) + "\n")
    fixed = len(SYSTEM) + len(json.dumps(SCHEMA))
    tin = sum(len(x[4]) + fixed for x in items) / CHARS_PER_TOKEN
    tout = OUT_TOKENS * len(items)
    print(f"window: {days} days to {retro.END_ISO} UTC · transcripts read once from {', '.join(retro.roots())}")
    print(f"sessions: {len(items)} to classify · skipped " + ", ".join(f"{n} {k}" for k, n in sorted(skip.items())))
    print(f"excerpts: {sum(1 for x in items if x[5])} cut to {MAX_CHARS} chars · median "
          f"{sorted(len(x[4]) for x in items)[len(items) // 2] if items else 0} chars · their sessions cost ${sum(x[3]['usd'] for x in items):,.0f} at list rates")
    print(f"tokens (~{CHARS_PER_TOKEN} chars each): in ~{tin / 1e6:.2f}M, out ~{tout / 1e6:.2f}M ({OUT_TOKENS}/session)")
    for m in ("claude-haiku-5-5", "claude-sonnet-5-5"):
        print(f"{m}: ~${retro.usd(tin, tout, 0, 0, m) / 2:.2f} at batch rates (half of list)")
    print(f"wrote {d}/requests.jsonl and {d}/sessions.tsv")
    if items:
        print("\n--- first excerpt, as sent (first 40 rows) ---\n" + "\n".join(items[0][4].splitlines()[:42]))
    return len(items), retro.usd(tin, tout, 0, 0, "claude-sonnet-5-5") / 2


LOST = "\nThe batch may exist: check the Console's batches before sending again."


def api(url, body=None):
    # A key file first: ANTHROPIC_API_KEY in a shell profile would move Claude Code itself onto API billing.
    p = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "anthropic", "batch-api-key")
    key = (open(p).read().strip() if os.path.isfile(p) else "") or os.environ.get("ANTHROPIC_API_KEY") \
        or sys.exit(f"no API key: write it to {p} (mode 600) or set ANTHROPIC_API_KEY")
    req = urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None, headers={
        "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            return r.read().decode()
    except urllib.error.HTTPError as e:
        sys.exit(f"{e.code} from {url}: {e.read().decode(errors='replace')[:500]}" + (LOST if body is not None and e.code >= 500 else ""))
    except OSError as e:   # a lost answer can follow a batch the API made: a second send would bill it twice
        sys.exit(f"{url}: {e}" + (LOST if body is not None else ""))


def results(d):
    """(path, its result lines) for each of DIR's results files."""
    for p in sorted(glob.glob(os.path.join(d, "results-*.jsonl"))):
        yield p, map(json.loads, open(p))


def send(d, *opts):
    a = list(opts)
    model = a[a.index("--model") + 1] if "--model" in a else "claude-sonnet-5-5"
    limit = int(a[a.index("--limit") + 1]) if "--limit" in a else None
    sent_f = os.path.join(d, "sent.tsv")
    batch_of = dict(l.rstrip("\n").split("\t")[::-1] for l in open(sent_f)) if os.path.isfile(sent_f) else {}
    # Left out: a request answered, or one whose batch hasn't ended; an errored, expired or canceled one goes again.
    skip = {c for c, b in batch_of.items() if not os.path.isfile(os.path.join(d, f"results-{b}.jsonl"))}
    skip |= {r["custom_id"] for _, rs in results(d) for r in rs if (r.get("result") or {}).get("type") == "succeeded"}
    reqs = [r for r in map(json.loads, open(os.path.join(d, "requests.jsonl"))) if r["custom_id"] not in skip][:limit]
    if not reqs:
        sys.exit("nothing left to send")
    for r in reqs:
        r["params"]["model"] = model
    b = json.loads(api(API, {"requests": reqs}))
    p = os.path.join(d, "batches.tsv")   # replaced whole: a cut-off write would lose the batch's id
    old = open(p).read() if os.path.isfile(p) else ""
    with open(p + ".part", "w") as f:
        f.write(old + f"{b['id']}\t{model}\t{len(reqs)}\t{b.get('created_at', '')}\n")
    os.replace(p + ".part", p)
    with open(sent_f, "a") as f:
        f.writelines(f"{b['id']}\t{r['custom_id']}\n" for r in reqs)
    print(f"sent {len(reqs)} requests as batch {b['id']} ({model}): {b.get('processing_status')}")


def fetch(d):
    for line in open(os.path.join(d, "batches.tsv")):
        bid = line.split("\t")[0]
        out = os.path.join(d, f"results-{bid}.jsonl")
        b = json.loads(api(f"{API}/{bid}"))
        print(f"{bid}: {b['processing_status']} {json.dumps(b.get('request_counts'))}")
        if b["processing_status"] == "ended" and b.get("results_url") and not os.path.isfile(out):
            res = api(b["results_url"])
            with open(out + ".part", "w") as f:
                f.write(res)
            os.replace(out + ".part", out)
            print(f"  results -> {out}")


def answers(d):
    """DIR's results: ({custom_id: its JSON answer}, {custom_id: why it has none}, $ spent at batch rates)."""
    models = {l.split("\t")[0]: l.split("\t")[1] for l in open(os.path.join(d, "batches.tsv"))}
    got, failed, spent = {}, {}, 0.0   # a request sent again counts once: its answer, else its last failure
    for p, rs in results(d):
        model = models.get(os.path.basename(p)[8:-6], "")
        for r in rs:
            res = r.get("result") or {}
            if res.get("type") != "succeeded":
                failed[r["custom_id"]] = res.get("type", "?")
                continue
            m = res["message"]
            spent += retro.usd(*retro.req_tokens(m.get("usage") or {}), model) / 2
            try:
                got[r["custom_id"]] = json.loads(next(b["text"] for b in m.get("content", []) if b.get("type") == "text"))
            except (StopIteration, ValueError):
                failed[r["custom_id"]] = f"no JSON report ({m.get('stop_reason')})"   # max_tokens: a cut answer
    return got, failed, spent


def report(d):
    ix = {r["custom_id"]: r for r in retro.tsv(d, "sessions.tsv")}
    got, failed, spent = answers(d)
    bad = collections.Counter(v for c, v in failed.items() if c not in got)
    fs = [(c, x) for c, v in got.items() for x in v.get("findings") or []]
    cell = lambda v: retro.clip(v, 160).replace("|", "/")
    who = lambda sid: cell(f"{ix.get(sid, {}).get('name') or 'unnamed'} ({sid[:8]})")
    print(f"# Batch waste pass\n\nSessions classified: {len(got)} of {len(ix)}"
          + (f" · failed: {', '.join(f'{n} {k}' for k, n in bad.items())}" if bad else "")
          + f" · batch cost ${spent:.2f}\n")
    print("## By type\n\n| type | findings | sessions | turns | minutes | counted | countable | judgment |\n|---|---|---|---|---|---|---|---|")
    for t in ["re_review", "stall", "rework", "wasted_turns", "other"]:
        xs = [x for _, x in fs if x.get("type") == t]
        hc = collections.Counter(x.get("heuristic") for x in xs)
        print(f"| {t} | {len(xs)} | {len({s for s, x in fs if x.get('type') == t})} | {sum(x.get('turns') or 0 for x in xs)}"
              f" | {sum(x.get('minutes') or 0 for x in xs)} | {hc['counted']} | {hc['countable']} | {hc['judgment']} |")
    print("\n## What retro's counts miss\n\nThe most common labels the model rated `countable` or `judgment` (turns summed):\n")
    lab = collections.defaultdict(list)
    for s, x in fs:
        if x.get("heuristic") != "counted":
            lab[(x.get("type"), (x.get("label") or "").lower().strip())].append((s, x))
    print("| type | label | findings | turns | minutes | example | fix |\n|---|---|---|---|---|---|---|")
    cost = lambda xs: (sum(x.get("turns") or 0 for _, x in xs), sum(x.get("minutes") or 0 for _, x in xs))
    for (t, l), xs in sorted(lab.items(), key=lambda kv: tuple(-v for v in cost(kv[1])))[:25]:
        s, x = max(xs, key=lambda sx: (sx[1].get("turns") or 0, sx[1].get("minutes") or 0))
        print(f"| {t} | {cell(l)} | {len(xs)} | {cost(xs)[0]} | {cost(xs)[1]} | {who(s)}: {cell(x.get('evidence'))} | {cell(x.get('fix'))} |")
    print("\n## Costliest waste\n\nSessions by waste share times their cost:\n\n| session | project | $ | share | $ wasted | outcome |\n|---|---|---|---|---|---|")
    top = sorted(got, key=lambda s: -float(ix.get(s, {}).get("usd") or 0) * float(got[s].get("waste_share") or 0))[:15]
    for s in top:
        u, sh = float(ix.get(s, {}).get("usd") or 0), float(got[s].get("waste_share") or 0)
        print(f"| {who(s)} | {cell(ix.get(s, {}).get('project', ''))} | {u:.2f} | {sh:.0%} | {u * sh:.2f} | {got[s].get('outcome')} |")
    total = sum(float(ix.get(s, {}).get("usd") or 0) for s in got)
    wasted = sum(float(ix.get(s, {}).get("usd") or 0) * float(got[s].get("waste_share") or 0) for s in got)
    print(f"\nWaste share by cost: ${wasted:,.0f} of ${total:,.0f} ({wasted / total if total else 0:.0%}).")
    print("\n## Outcomes\n\n" + ", ".join(f"{k} {n}" for k, n in collections.Counter(v.get("outcome") for v in got.values()).most_common()))


CMDS = {"build": build, "send": send, "fetch": fetch, "report": report}

if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in CMDS:
        sys.exit(__doc__)
    CMDS[sys.argv[1]](*sys.argv[2:])
