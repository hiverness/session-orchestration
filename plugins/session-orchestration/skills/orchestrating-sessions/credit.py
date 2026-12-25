"""swarm credit: shared dollar ledger and cap for metered API accounts (config plan.metered)."""
import calendar
from contextlib import contextmanager
from datetime import datetime
from decimal import Decimal, InvalidOperation, ROUND_CEILING, ROUND_FLOOR, ROUND_HALF_UP
import fcntl
import json
import math
import os
import re
import secrets
import subprocess
import sys
import time

LIMIT_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,63}$")
TOOL_RE = re.compile(r"^[A-Za-z0-9._-]{1,64}$")
KEY_RE = re.compile(r"^(keychain|file):[^\n\r\t]+$")
NUM_RE = re.compile(r"^-?[0-9]+(?:\.[0-9]+)?$")
ALLOWED_KEYS = frozenset(
    {"provider", "cap_month", "cap_task", "tools", "balance", "renews", "key", "auto", "projects"}
)
VALID_PROVIDERS = frozenset({"claude", "google"})
QUANT = Decimal("0.0001")


class LedgerError(Exception):
    """A ledger that can't be read whole: its spend is unknown, so nothing more is given out."""


def cmd_name(sub):
    if os.environ.get("SWARM_OLD"):
        return f"session-status --credit-{sub}"
    return f"swarm credit {sub}"


def die(msg, code=2):
    print(msg, file=sys.stderr)
    sys.exit(code)


def warn(msg):
    print(f"warning: {msg}", file=sys.stderr)


def now_epoch():
    override = os.environ.get("CREDIT_NOW", "")
    if override and re.fullmatch(r"[0-9]+", override):
        return int(override)
    return int(time.time())


def user_config_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "session-orchestration", "config.json")


def metered_dir():
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    return os.path.join(base, "session-orchestration", "metered")


def lib_path():
    return os.environ.get("CREDIT_LIB") or os.path.abspath(
        os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "lib.sh")
    )


def to_num(d):
    q = d.quantize(QUANT, rounding=ROUND_HALF_UP)
    if q == q.to_integral_value():
        return int(q)
    return float(q.normalize())


def fmt_usd(d):
    q = d.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    return f"-${-q:.2f}" if q < 0 else f"${q:.2f}"


def norm_path(p):
    if p == "~":
        p = os.path.expanduser("~")
    elif p.startswith("~/"):
        p = os.path.join(os.path.expanduser("~"), p[2:])
    p = os.path.realpath(p)
    return p.rstrip("/") or "/"


def parse_json_usd(val, allow_negative=False):
    """A JSON amount on the ledger's grid, rounded down (a cap never grows), else None."""
    if isinstance(val, bool) or not isinstance(val, (int, float)):
        return None
    if isinstance(val, float) and not math.isfinite(val):
        return None
    try:
        d = Decimal(str(val)).quantize(QUANT, rounding=ROUND_FLOOR)
    except InvalidOperation:
        return None
    return d if allow_negative or d >= 0 else None


def parse_cli_usd(s, allow_negative=False, allow_zero=True):
    """An amount from the command line on the ledger's grid, rounded up (a cost is never undercounted), else None."""
    if not NUM_RE.fullmatch(s):
        return None
    try:
        d = Decimal(s).quantize(QUANT, rounding=ROUND_CEILING)
    except InvalidOperation:
        return None
    if not allow_negative and d < 0:
        return None
    if not allow_zero and d == 0:
        return None
    return d


def clean_line(text, limit=200):
    s = re.sub(r"[\x00-\x1f\x7f]+", " ", text).strip()
    return s[:limit]


def validate_entry(name, raw):
    if not isinstance(name, str) or not LIMIT_RE.fullmatch(name):
        return None, "limit name must match [a-z0-9][a-z0-9._-]*"
    if not isinstance(raw, dict):
        return None, "not a JSON object"
    unknown = sorted(set(raw.keys()) - ALLOWED_KEYS)
    if unknown:
        return None, f"unknown field(s): {', '.join(unknown)}"

    provider = raw.get("provider")
    if not isinstance(provider, str) or provider not in VALID_PROVIDERS:
        return None, "provider must be claude or google"

    cap_month_raw = raw.get("cap_month")
    if cap_month_raw is None:
        cap_month = Decimal(0)
    else:
        cap_month = parse_json_usd(cap_month_raw)
        if cap_month is None:
            return None, "cap_month must be a non-negative number"

    cap_task_raw = raw.get("cap_task")
    if cap_task_raw is None:
        cap_task = Decimal(0)
    else:
        cap_task = parse_json_usd(cap_task_raw)
        if cap_task is None:
            return None, "cap_task must be a non-negative number"

    tools_raw = raw.get("tools")
    tools = {}
    if tools_raw is not None:
        if not isinstance(tools_raw, dict):
            return None, "tools must be a JSON object"
        for tname, tcfg in tools_raw.items():
            if not isinstance(tname, str) or not TOOL_RE.fullmatch(tname):
                return None, f"tools.{tname!r} is not a valid tool name"
            if not isinstance(tcfg, dict):
                return None, f"tools.{tname} must be a JSON object"
            tunknown = sorted(set(tcfg.keys()) - {"cap_task"})
            if tunknown:
                return None, f"tools.{tname} has unknown field(s): {', '.join(tunknown)}"
            if "cap_task" in tcfg and tcfg["cap_task"] is not None:
                tc = parse_json_usd(tcfg["cap_task"])
                if tc is None:
                    return None, f"tools.{tname}.cap_task must be a non-negative number"
                tools[tname] = {"cap_task": tc}
            else:
                tools[tname] = {}

    balance_raw = raw.get("balance")
    if balance_raw is None:
        balance = cap_month
    else:
        balance = parse_json_usd(balance_raw)
        if balance is None:
            return None, "balance must be a non-negative number"

    renews = raw.get("renews")
    if isinstance(renews, bool) or not isinstance(renews, int) or not (1 <= renews <= 31):
        return None, "renews must be an integer 1 to 31"

    key_raw = raw.get("key")
    if key_raw is None or key_raw == "":
        key = ""
    elif (
        isinstance(key_raw, str)
        and KEY_RE.fullmatch(key_raw)
        and key_raw.split(":", 1)[1].strip() != ""
    ):
        key = key_raw
    else:
        # Never echo key_raw: a user may have pasted a secret value by mistake.
        return None, 'key must be "keychain:NAME" or "file:PATH"'

    auto_raw = raw.get("auto")
    if auto_raw is None:
        auto = False
    elif isinstance(auto_raw, bool):
        auto = auto_raw
    else:
        return None, "auto must be a boolean"

    proj_raw = raw.get("projects")
    if proj_raw is None:
        projects = []
        raw_projects = []
    elif proj_raw == "all":
        projects = "all"
        raw_projects = "all"
    elif isinstance(proj_raw, list):
        projects = []
        raw_projects = []
        for item in proj_raw:
            if not isinstance(item, str) or not item or "\n" in item or "\r" in item:
                return None, 'projects must be "all" or a list of absolute paths'
            if not (item.startswith("/") or item.startswith("~/")):
                return None, 'projects entries must be absolute paths (or ~/...)'
            projects.append(norm_path(item))
            raw_projects.append(item)
    else:
        return None, 'projects must be "all" or a list of absolute paths'

    return {
        "provider": provider,
        "cap_month": cap_month,
        "cap_task": cap_task,
        "tools": tools,
        "balance": balance,
        "renews": renews,
        "key": key,
        "auto": auto,
        "projects": projects,
        "raw_projects": raw_projects,
    }, None


def load_metered_config(filter_limit=None):
    """Read plan.metered from user_config directly (never coord_json or project files)."""
    cfg_path = user_config_path()
    if not os.path.exists(cfg_path):
        return {}, {}, None
    try:
        with open(cfg_path, encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, json.JSONDecodeError, ValueError):
        msg = f"{cfg_path} is not a JSON object"
        warn(f"config plan.metered ({msg}) is not valid: all metered accounts off")
        return {}, {}, msg
    if not isinstance(data, dict):
        msg = f"{cfg_path} is not a JSON object"
        warn(f"config plan.metered ({msg}) is not valid: all metered accounts off")
        return {}, {}, msg

    plan = data.get("plan")
    if plan is None:
        return {}, {}, None
    if not isinstance(plan, dict):
        msg = "plan is not a JSON object"
        warn(f"config plan.metered ({msg}) is not valid: all metered accounts off")
        return {}, {}, msg

    metered = plan.get("metered")
    if metered is None:
        return {}, {}, None
    if not isinstance(metered, dict):
        msg = "plan.metered is not a JSON object"
        warn(f"config plan.metered ({msg}) is not valid: all metered accounts off")
        return {}, {}, msg

    entries, invalid = {}, {}
    for name, raw in metered.items():
        if filter_limit is not None and name != filter_limit:
            continue
        parsed, err = validate_entry(name, raw)
        if err is not None:
            warn(f"config plan.metered.{name} is not valid ({err}): account off")
            invalid[name] = err
        else:
            entries[name] = parsed
    return entries, invalid, None


def project_context(need_providers=True):
    """Return (providers_set, canonical_root) via lib.sh; a worktree counts as its main checkout."""
    script = (
        '. "$1"\n'
        + ("plan_providers\n" if need_providers else "")
        + "printf '\\0'\n"
        + 'cd_dir=.\n'
        + 'if gd=$(git rev-parse --path-format=absolute --git-dir 2>/dev/null) &&\n'
        + '   gc=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) &&\n'
        + '   [ "$gd" != "$gc" ] && [ "${gc##*/}" = .git ]; then\n'
        + '  cd_dir=${gc%/.git}\n'
        + '  p=$(git rev-parse --show-prefix); [ ! -d "$cd_dir/$p" ] || cd_dir=$cd_dir/$p\n'
        + 'fi\n'
        + '(cd "$cd_dir" 2>/dev/null && find_root)\n'
    )
    res = subprocess.run(
        ["bash", "-c", script, "_", lib_path()],
        stdout=subprocess.PIPE,
        stderr=None,
        text=True,
    )
    parts = res.stdout.split("\0", 1)
    providers = {line.strip() for line in parts[0].splitlines() if line.strip()} if need_providers else set()
    root_raw = parts[1].strip() if len(parts) > 1 else ""
    root = norm_path(root_raw) if root_raw else norm_path(os.getcwd())
    return providers, root


def renewal_dt(year, month, renews):
    last = calendar.monthrange(year, month)[1]
    return datetime(year, month, min(renews, last), 0, 0, 0)


def cycle_bounds(now_ts, renews):
    now_dt = datetime.fromtimestamp(now_ts)
    this_ren = renewal_dt(now_dt.year, now_dt.month, renews)
    if now_dt >= this_ren:
        start_dt = this_ren
        ny, nm = (now_dt.year + 1, 1) if now_dt.month == 12 else (now_dt.year, now_dt.month + 1)
        end_dt = renewal_dt(ny, nm, renews)
    else:
        end_dt = this_ren
        py, pm = (now_dt.year - 1, 12) if now_dt.month == 1 else (now_dt.year, now_dt.month - 1)
        start_dt = renewal_dt(py, pm, renews)
    today_dt = datetime(now_dt.year, now_dt.month, now_dt.day, 0, 0, 0)
    days_left = max(1, (end_dt.date() - now_dt.date()).days)
    return int(start_dt.timestamp()), int(end_dt.timestamp()), int(today_dt.timestamp()), days_left


def ledger_path(limit):
    return os.path.join(metered_dir(), f"{limit}.jsonl")


@contextmanager
def ledger_lock(limit):
    lpath = ledger_path(limit)
    try:
        os.makedirs(os.path.dirname(lpath), exist_ok=True)
        with open(lpath + ".flock", "a+") as fh:   # closing it frees the lock
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
            yield lpath
    except OSError as e:
        raise LedgerError(f"ledger not written: {lpath} ({e.strerror or e})") from e


def append_row(path, row):
    """Append ROW whole or not at all; the caller holds the ledger's lock."""
    line = (json.dumps(row, separators=(",", ":")) + "\n").encode("utf-8")
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_APPEND, 0o600)
    try:
        size = os.fstat(fd).st_size
        if size and os.pread(fd, 1, size - 1) != b"\n":
            line = b"\n" + line   # never join a cut-off last line
        try:
            if os.write(fd, line) != len(line):
                raise OSError("short write")
            os.fsync(fd)
        except OSError:
            os.ftruncate(fd, size)
            raise
    finally:
        os.close(fd)


def read_ledger(path):
    reserves = {}
    settled = {}
    records = []
    marked_out = None
    marked_used = None
    n = 0
    try:
        with open(path, encoding="utf-8") as fh:
            for n, line in enumerate(fh, 1):
                if not line.strip():
                    continue
                row = json.loads(line)
                kind, at, rid = row["kind"], row["at"], row["id"]
                usd = parse_json_usd(row["usd"], allow_negative=kind == "record")
                if isinstance(at, bool) or not isinstance(at, int) or usd is None or not isinstance(rid, str):
                    raise ValueError
                if kind == "reserve" and rid not in reserves:
                    reserves[rid] = {"at": at, "by": row["by"], "project": row["project"], "task": row["task"], "usd": usd}
                elif kind == "settle" and rid in reserves and rid not in settled:
                    settled[rid] = usd
                elif kind == "record":
                    records.append({"at": at, "by": row["by"], "usd": usd})
                elif kind == "mark" and row["state"] == "ok":
                    marked_out = marked_used = None
                elif kind == "mark" and row["state"] == "out":
                    marked_out = (at, row["why"])
                elif kind == "mark" and row["state"] == "used":
                    marked_used = (at, row["why"])
                else:
                    raise ValueError
    except FileNotFoundError:
        pass
    except OSError as e:
        raise LedgerError(f"ledger unreadable: {path} ({e.strerror})") from e
    except (ValueError, KeyError, TypeError) as e:
        raise LedgerError(f"ledger damaged after line {max(n - 1, 0)}: {path}") from e
    return reserves, settled, records, marked_out, marked_used


def aggregate_cycle(entry, limit, now_ts):
    start_ts, end_ts, today_ts, days_left = cycle_bounds(now_ts, entry["renews"])
    reserves, settled, records, marked_out, marked_used = read_ledger(ledger_path(limit))

    spent_raw = Decimal(0)
    reserved = Decimal(0)
    before_today = Decimal(0)
    today_spend = Decimal(0)
    by = {}
    task_used = {}

    def add_by(tool, field, amt):
        if tool not in by:
            by[tool] = {"spent": Decimal(0), "reserved": Decimal(0)}
        by[tool][field] += amt

    for rid, r in reserves.items():
        if not (start_ts <= r["at"] < end_ts):
            continue
        if rid in settled:
            amt = settled[rid]
            spent_raw += amt
            add_by(r["by"], "spent", amt)
        else:
            amt = r["usd"]
            reserved += amt
            add_by(r["by"], "reserved", amt)
        tk = (r["project"], r["task"])
        task_used[tk] = task_used.get(tk, Decimal(0)) + amt
        if r["at"] < today_ts:
            before_today += amt
        else:
            today_spend += amt

    for rec in records:
        if not (start_ts <= rec["at"] < end_ts):
            continue
        amt = rec["usd"]
        spent_raw += amt
        add_by(rec["by"], "spent", amt)
        if rec["at"] < today_ts:
            before_today += amt
        else:
            today_spend += amt

    cap = min(entry["cap_month"], entry["balance"])
    spent = max(Decimal(0), spent_raw)
    left = max(Decimal(0), cap - spent - reserved)
    left_this_morning = max(Decimal(0), cap - max(Decimal(0), before_today))
    today_share = left_this_morning / Decimal(days_left)
    is_short = (left > 0) and (today_spend >= today_share)
    active_out = marked_out
    active_used = marked_used if (marked_used is not None and marked_used[0] >= start_ts) else None

    return {
        "start_ts": start_ts,
        "end_ts": end_ts,
        "days_left": days_left,
        "cap": cap,
        "spent": spent,
        "reserved": reserved,
        "left": left,
        "today_spend": today_spend,
        "today_share": today_share,
        "is_short": is_short,
        "by": by,
        "task_used": task_used,
        "active_out": active_out,
        "active_used": active_used,
        "reserves": reserves,
    }


def project_block_reason(limit, entry, providers, root):
    if entry["provider"] not in providers:
        return f"project plan.providers does not allow {entry['provider']}"
    projects = entry["projects"]
    if projects == "all":
        return None
    if not projects:
        return f"plan.metered.{limit}.projects is unset (no projects allowed)"
    if root not in projects:
        return f"project {root} is not in plan.metered.{limit}.projects"
    return None


def entry_out_reason(limit, entry, providers, root):
    if entry["cap_month"] <= 0:
        return "cap_month is off"
    has_tool_cap = any(
        t.get("cap_task", Decimal(0)) > 0 for t in entry["tools"].values()
    )
    if entry["cap_task"] <= 0 and not has_tool_cap:
        return "cap_task is off"
    if not entry["key"]:
        return "no key named"
    p_why = project_block_reason(limit, entry, providers, root)
    if p_why is not None:
        return p_why
    return None


def empty_status(limit, why):
    return {
        "limit": limit,
        "provider": "",
        "state": "out",
        "cap_month": 0,
        "cap_task": 0,
        "spent": 0,
        "reserved": 0,
        "left": 0,
        "at": None,
        "auto": False,
        "by": {},
        "why": why,
    }


def eval_status(limit, entry, invalid_reason, global_err, providers, root, now_ts):
    if global_err is not None:
        return empty_status(limit, f"mistyped config: {global_err}")
    if invalid_reason is not None:
        return empty_status(limit, f"mistyped config entry: {invalid_reason}")
    if entry is None:
        return empty_status(limit, f"no metered limit {limit} configured")

    try:
        agg = aggregate_cycle(entry, limit, now_ts)
    except LedgerError as e:
        return empty_status(limit, str(e))
    out_why = entry_out_reason(limit, entry, providers, root)
    why = None
    if out_why is not None:
        state = "out"
        why = out_why
    elif agg["active_out"] is not None:
        state = "out"
        mwhy = agg["active_out"][1]
        why = f"marked out: {mwhy}" if mwhy else "marked out"
    elif agg["active_used"] is not None:
        state = "used"
        mwhy = agg["active_used"][1]
        why = f"marked used: {mwhy}" if mwhy else "marked used"
    elif agg["left"] <= 0:
        state = "used"
    elif agg["is_short"]:
        state = "short"
    else:
        state = "room"

    by_out = {
        tool: {"spent": to_num(v["spent"]), "reserved": to_num(v["reserved"])}
        for tool, v in sorted(agg["by"].items())
    }
    obj = {
        "limit": limit,
        "provider": entry["provider"],
        "state": state,
        "cap_month": to_num(entry["cap_month"]),
        "cap_task": to_num(entry["cap_task"]),
        "spent": to_num(agg["spent"]),
        "reserved": to_num(agg["reserved"]),
        "left": to_num(agg["left"]),
        "at": agg["end_ts"],
        "auto": entry["auto"],
        "by": by_out,
    }
    if why is not None:
        obj["why"] = why
    return obj


def fmt_status_line(obj, cap=None):
    limit = obj["limit"]
    state = obj["state"]
    why = obj.get("why")
    if state == "out":
        return f"{limit}: out ({why})" if why else f"{limit}: out"
    ren = datetime.fromtimestamp(obj["at"]).strftime("%Y-%m-%d") if obj.get("at") is not None else "?"
    if state == "used" and why:
        return f"{limit}: used ({why}; renews {ren})"
    if cap is None:
        cap = Decimal(str(obj["cap_month"]))
    return (
        f"{limit}: {state} · {fmt_usd(Decimal(str(obj['spent'])))} spent, "
        f"{fmt_usd(Decimal(str(obj['reserved'])))} reserved, "
        f"{fmt_usd(Decimal(str(obj['left'])))} left of {fmt_usd(cap)} (renews {ren})"
    )


def cmd_config():
    entries, _, _ = load_metered_config()
    out = {}
    for name in sorted(entries):
        e = entries[name]
        item = {
            "provider": e["provider"],
            "cap_month": to_num(e["cap_month"]),
            "cap_task": to_num(e["cap_task"]),
            "balance": to_num(e["balance"]),
            "renews": e["renews"],
            "auto": e["auto"],
            "projects": e["raw_projects"],
        }
        if e["tools"]:
            item["tools"] = {
                t: ({"cap_task": to_num(v["cap_task"])} if "cap_task" in v else {})
                for t, v in sorted(e["tools"].items())
            }
        if e["key"]:
            item["key"] = e["key"]
        out[name] = item
    print(json.dumps(out, separators=(",", ":"), sort_keys=True))


def cmd_status(args):
    usage = f"usage: {cmd_name('status')} [LIMIT] [--json]"
    as_json = False
    pos = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--json":
            as_json = True
        elif a.startswith("-"):
            die(usage)
        else:
            pos.append(a)
        i += 1
    if len(pos) > 1:
        die(usage)
    limit = pos[0] if pos else None
    if limit is not None and not LIMIT_RE.fullmatch(limit):
        die(usage)

    now_ts = now_epoch()
    entries, invalid, global_err = load_metered_config(filter_limit=limit)
    providers, root = project_context(need_providers=True)

    if limit is not None:
        entry = entries.get(limit)
        obj = eval_status(limit, entry, invalid.get(limit), global_err, providers, root, now_ts)
        if as_json:
            print(json.dumps(obj, separators=(",", ":")))
        else:
            cap = min(entry["cap_month"], entry["balance"]) if entry is not None else None
            print(fmt_status_line(obj, cap=cap))
        return

    names = sorted(set(entries.keys()) | set(invalid.keys()))
    if not names:
        if as_json:
            print("[]")
        else:
            why = f"mistyped config: {global_err}" if global_err else "no metered accounts configured"
            print(f"out ({why})")
        return

    objs = [
        (entries.get(n), eval_status(n, entries.get(n), invalid.get(n), global_err, providers, root, now_ts))
        for n in names
    ]
    if as_json:
        print(json.dumps([obj for _, obj in objs], separators=(",", ":")))
    else:
        for entry, obj in objs:
            cap = min(entry["cap_month"], entry["balance"]) if entry is not None else None
            print(fmt_status_line(obj, cap=cap))


def refuse_reserve(why, as_json, at=None):
    if as_json:
        obj = {"why": why}
        if at is not None:
            obj["at"] = at
        print(json.dumps(obj, separators=(",", ":")))
    else:
        tail = f" (renews {datetime.fromtimestamp(at).strftime('%Y-%m-%d')})" if at is not None else ""
        print(f"refused: {why}{tail}")
    sys.exit(4)


def cmd_reserve(args):
    usage = f"usage: {cmd_name('reserve')} LIMIT TASK --by TOOL [--want USD] [--exact] [--json]"
    as_json = False
    exact = False
    by_tool = None
    want_raw = None
    pos = []
    i = 0
    end_opts = False
    while i < len(args):
        a = args[i]
        if not end_opts and a == "--":
            end_opts = True
        elif not end_opts and a == "--json":
            as_json = True
        elif not end_opts and a == "--exact":
            exact = True
        elif not end_opts and a == "--by":
            i += 1
            if i >= len(args):
                die(usage)
            by_tool = args[i]
        elif not end_opts and a == "--want":
            i += 1
            if i >= len(args):
                die(usage)
            want_raw = args[i]
        elif not end_opts and a.startswith("-"):
            die(usage)
        else:
            pos.append(a)
        i += 1

    if len(pos) != 2 or not by_tool:
        die(usage)
    limit, task = pos
    if not LIMIT_RE.fullmatch(limit) or not TOOL_RE.fullmatch(by_tool):
        die(usage)
    if not task or "\n" in task or "\r" in task or len(task) > 200:
        die(usage)
    want = None
    if want_raw is not None:
        want = parse_cli_usd(want_raw, allow_negative=False, allow_zero=False)
        if want is None:
            die(usage)

    entries, invalid, global_err = load_metered_config(filter_limit=limit)
    if global_err is not None:
        refuse_reserve(f"mistyped config: {global_err}", as_json)
    if limit in invalid:
        refuse_reserve(f"mistyped config entry: {invalid[limit]}", as_json)
    entry = entries.get(limit)
    if entry is None:
        refuse_reserve(f"no metered limit {limit} configured", as_json)

    providers, root = project_context(need_providers=True)
    out_why = entry_out_reason(limit, entry, providers, root)
    if out_why is not None:
        refuse_reserve(out_why, as_json)

    tool_cfg = entry["tools"].get(by_tool)
    if tool_cfg is not None and "cap_task" in tool_cfg:
        tool_cap = tool_cfg["cap_task"]
    else:
        tool_cap = entry["cap_task"]
    if tool_cap <= 0:
        refuse_reserve(f"cap_task is off for {by_tool}", as_json)
    if want is None:
        want = tool_cap

    with ledger_lock(limit) as lpath:
        now_ts = now_epoch()   # under the lock: a wait for it may cross the renewal
        agg = aggregate_cycle(entry, limit, now_ts)
        end_ts = agg["end_ts"]
        if agg["active_out"] is not None:
            mwhy = agg["active_out"][1]
            refuse_reserve(f"marked out: {mwhy}" if mwhy else "marked out", as_json)
        if agg["active_used"] is not None:
            mwhy = agg["active_used"][1]
            refuse_reserve(f"marked used: {mwhy}" if mwhy else "marked used", as_json, at=end_ts)

        left = agg["left"]
        task_used = agg["task_used"].get((root, task), Decimal(0))
        task_left = max(Decimal(0), tool_cap - task_used)
        budget = min(want, task_left, left)

        if left <= 0:
            refuse_reserve("monthly cap reached", as_json, at=end_ts)
        if task_left <= 0:
            refuse_reserve(f"task cap reached for {task}", as_json, at=end_ts)
        if exact and budget < want:
            if want > tool_cap or want > agg["cap"]:
                refuse_reserve(f"wanted {to_num(want)} exceeds cap", as_json)
            refuse_reserve(f"only {to_num(budget)} available of {to_num(want)} wanted", as_json, at=end_ts)
        if budget <= 0:
            refuse_reserve("no budget left", as_json, at=end_ts)

        res_id = f"{limit}:{secrets.token_hex(6)}"
        while res_id in agg["reserves"]:
            res_id = f"{limit}:{secrets.token_hex(6)}"
        row = {
            "at": now_ts,
            "id": res_id,
            "by": by_tool,
            "project": root,
            "task": task,
            "kind": "reserve",
            "usd": to_num(budget),
        }
        append_row(lpath, row)

    if as_json:
        print(json.dumps({"id": res_id, "budget": to_num(budget)}, separators=(",", ":")))
    else:
        print(f"reserved {res_id} {fmt_usd(budget)}")


def cmd_settle(args):
    usage = f"usage: {cmd_name('settle')} ID (USD | --unknown) [--json]"
    as_json = False
    unknown = False
    pos = []
    i = 0
    end_opts = False
    while i < len(args):
        a = args[i]
        if not end_opts and a == "--":
            end_opts = True
        elif not end_opts and a == "--json":
            as_json = True
        elif not end_opts and a == "--unknown":
            unknown = True
        elif not end_opts and a.startswith("-"):
            die(usage)
        else:
            pos.append(a)
        i += 1

    if unknown:
        if len(pos) != 1:
            die(usage)
        res_id, usd = pos[0], None
    else:
        if len(pos) != 2:
            die(usage)
        res_id = pos[0]
        usd = parse_cli_usd(pos[1], allow_negative=False, allow_zero=True)
        if usd is None:
            die(usage)
    if not res_id or "\n" in res_id or "\r" in res_id:
        die(usage)

    limit = res_id.split(":", 1)[0]   # an id is LIMIT:HEX
    if not LIMIT_RE.fullmatch(limit) or not os.path.exists(ledger_path(limit)):
        die(f"credit settle: unknown reservation {res_id}", code=1)

    now_ts = now_epoch()
    with ledger_lock(limit) as lpath:
        reserves, settled, _, _, _ = read_ledger(lpath)
        if res_id not in reserves:
            die(f"credit settle: unknown reservation {res_id}", code=1)
        if res_id in settled:
            die(f"credit settle: reservation {res_id} is already settled", code=1)
        r = reserves[res_id]
        actual = r["usd"] if unknown else usd
        row = {
            "at": now_ts,
            "id": res_id,
            "by": r["by"],
            "project": r["project"],
            "task": r["task"],
            "kind": "settle",
            "usd": to_num(actual),
        }
        if unknown:
            row["unknown"] = True
        append_row(lpath, row)

    freed = max(Decimal(0), r["usd"] - actual)
    if as_json:
        out = {
            "id": res_id,
            "limit": limit,
            "usd": to_num(actual),
            "reserved": to_num(r["usd"]),
            "freed": to_num(freed),
        }
        if unknown:
            out["unknown"] = True
        print(json.dumps(out, separators=(",", ":")))
    else:
        if unknown:
            print(f"settled {res_id} {fmt_usd(actual)} (unknown: kept full reservation as spent)")
        else:
            print(f"settled {res_id} {fmt_usd(actual)} (reserved {fmt_usd(r['usd'])}, freed {fmt_usd(freed)})")


def cmd_record(args):
    usage = f"usage: {cmd_name('record')} LIMIT USD --by TOOL [--json]"
    as_json = False
    by_tool = None
    pos = []
    i = 0
    end_opts = False
    while i < len(args):
        a = args[i]
        if not end_opts and a == "--":
            end_opts = True
        elif not end_opts and a == "--json":
            as_json = True
        elif not end_opts and a == "--by":
            i += 1
            if i >= len(args):
                die(usage)
            by_tool = args[i]
        elif not end_opts and a.startswith("-") and not NUM_RE.fullmatch(a):
            die(usage)
        else:
            pos.append(a)
        i += 1

    if len(pos) != 2 or not by_tool:
        die(usage)
    limit, usd_raw = pos
    if not LIMIT_RE.fullmatch(limit) or not TOOL_RE.fullmatch(by_tool):
        die(usage)
    usd = parse_cli_usd(usd_raw, allow_negative=True, allow_zero=True)
    if usd is None:
        die(usage)

    entries, invalid, global_err = load_metered_config(filter_limit=limit)
    if global_err is not None or limit in invalid or limit not in entries:
        die(f"credit record: no valid metered limit {limit} in plan.metered", code=2)

    _, root = project_context(need_providers=False)
    with ledger_lock(limit) as lpath:
        now_ts = now_epoch()
        if usd < 0:   # below 0 it would be credit that hides later spend from the cap
            spent = aggregate_cycle(entries[limit], limit, now_ts)["spent"]
            if spent + usd < 0:
                die(f"credit record: {fmt_usd(usd)} is more than the {fmt_usd(spent)} spent this cycle")
        row = {
            "at": now_ts,
            "id": "",
            "by": by_tool,
            "project": root,
            "task": "",
            "kind": "record",
            "usd": to_num(usd),
        }
        append_row(lpath, row)

    if as_json:
        print(json.dumps({"limit": limit, "by": by_tool, "usd": to_num(usd), "at": now_ts}, separators=(",", ":")))
    else:
        print(f"recorded {fmt_usd(usd)} on {limit} by {by_tool}")


def cmd_mark(args):
    usage = f"usage: {cmd_name('mark')} LIMIT out|used|ok [--why TEXT] [--by TOOL] [--json]"
    as_json = False
    why_raw = None
    by_tool = ""
    pos = []
    i = 0
    end_opts = False
    while i < len(args):
        a = args[i]
        if not end_opts and a == "--":
            end_opts = True
        elif not end_opts and a == "--json":
            as_json = True
        elif not end_opts and a == "--why":
            i += 1
            if i >= len(args):
                die(usage)
            why_raw = args[i]
        elif not end_opts and a == "--by":
            i += 1
            if i >= len(args):
                die(usage)
            by_tool = args[i]
        elif not end_opts and a.startswith("-"):
            die(usage)
        else:
            pos.append(a)
        i += 1

    if len(pos) != 2:
        die(usage)
    limit, state = pos
    if not LIMIT_RE.fullmatch(limit) or state not in ("out", "used", "ok"):
        die(usage)
    if by_tool and not TOOL_RE.fullmatch(by_tool):
        die(usage)
    why = clean_line(why_raw) if why_raw is not None else ""
    if state in ("out", "used") and not why:
        die(usage)

    entries, invalid, global_err = load_metered_config(filter_limit=limit)
    if global_err is not None or limit in invalid or limit not in entries:
        die(f"credit mark: no valid metered limit {limit} in plan.metered", code=2)

    _, root = project_context(need_providers=False)
    now_ts = now_epoch()
    with ledger_lock(limit) as lpath:
        row = {
            "at": now_ts,
            "id": "",
            "by": by_tool,
            "project": root,
            "task": "",
            "kind": "mark",
            "usd": 0,
            "state": state,
            "why": why,
        }
        append_row(lpath, row)

    if as_json:
        print(json.dumps({"limit": limit, "state": state, "why": why, "at": now_ts}, separators=(",", ":")))
    else:
        print(f"marked {limit} {state}" + (f": {why}" if why else ""))


def main():
    args = sys.argv[1:]
    if not args:
        die("usage: credit.py --config | --credit-status | --credit-reserve | --credit-settle | --credit-record | --credit-mark")
    mode = args[0]
    rest = args[1:]
    if mode == "--config":
        cmd_config()
    elif mode == "--credit-status":
        cmd_status(rest)
    elif mode == "--credit-reserve":
        cmd_reserve(rest)
    elif mode == "--credit-settle":
        cmd_settle(rest)
    elif mode == "--credit-record":
        cmd_record(rest)
    elif mode == "--credit-mark":
        cmd_mark(rest)
    else:
        die(f"credit.py: unknown mode {mode}")


if __name__ == "__main__":
    try:
        main()
    except LedgerError as e:
        if sys.argv[1] == "--credit-reserve":
            refuse_reserve(str(e), "--json" in sys.argv)
        die(f"credit: {e}", code=5)
