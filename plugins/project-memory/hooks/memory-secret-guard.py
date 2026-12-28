#!/usr/bin/env python3
"""Guard for project memory and friction case writes (called by memory-secret-guard.sh). Before the tool runs it refuses
secrets, and an Edit or Write that adds a dated entry to a memory index with topic files. What a Bash command will write
can't be read from its text, so the index is measured before it and again after it, and growth is told to the session."""
from collections import Counter
import glob as glob_mod
import importlib.machinery
import importlib.util
import json
import os
import re
import shlex
import sys
import time

IS_DARWIN = sys.platform == "darwin"
PROJECT_MEM_LINE_RE = re.compile(r"^[^`\n]*[Pp]roject memory[^`\n]*:[^\S\n]*`([^`\n]+)`")
VAR_ASSIGN_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=(.*)$")
VAR_REF_RE = re.compile(r"\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))")
# shlex joins adjacent punctuation (`&&` + newline) into one token; this splits it back into shell operators.
PUNCT_RUN_RE = re.compile(r"[;&|()\n<>]+")
SHELL_OP_RE = re.compile(r"&>>?|>>?[|&]?|<<<|<<|<&|<|\|\||&&|;;|[;&|()\n]")
# The lookbehind starts a match at a token's start only, so a long token is scanned once, not from every character.
EMBEDDED_MD_RE = re.compile(r"""(?<![^\s'"`()\[\]{},;<>|&=:])[^\s'"`()\[\]{},;<>|&=:]+\.md\b""")
HEREDOC_RE = re.compile(r"""(?<!<)<<-?[ \t]*(['"]?)\\?([A-Za-z0-9_.-]+)\1""")
ISO_DATE = r"(?<!\d)20\d\d-\d\d-\d\d(?!\d)"
# An entry: a list item with a date anywhere, or a line or table row that starts with one.
ENTRY_RE = re.compile(rf"(?:[-*+]|\d+[.)])\s.*?{ISO_DATE}|[|>\s]*[*_`\[(]*{ISO_DATE}")
TOPIC_ROW_RE = re.compile(r"[-*+|]\s*\[?`?[\w./-]+\.md\b")  # a row or bullet that starts with a topic file's name
RESET = "\0reset"  # token between two readings of one command: start again from the session's folder

READ_ONLY_CMDS = {
    "grep", "egrep", "fgrep", "rg", "ag", "ack", "cat", "head", "tail", "less", "more",
    "wc", "ls", "stat", "file", "md5", "md5sum", "shasum", "sha256sum", "diff", "cmp",
    "test", "[", "[[", "cd", "pushd", "popd", "pwd", "echo", "printf", "true", "false",
    "basename", "dirname", "realpath", "readlink", "uniq", "cut", "tr", "jq", "secret-check",
}
GIT_READ_ONLY_SUBS = {"status", "diff", "log", "show", "grep", "rev-parse", "branch", "tag", "ls-files",
                      "add", "rm", "push", "fetch"}  # the last four write no text into a file
CASES_READ_ONLY_SUBS = {"list", "count", "store", "root", "tasks"}


def norm_fs(p):
    return p.lower() if IS_DARWIN else p


def deny(reason):
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        }
    }))
    sys.exit(0)


def load_checker(checker_path):
    try:
        loader = importlib.machinery.SourceFileLoader("secret_check", checker_path)
        spec = importlib.util.spec_from_loader("secret_check", loader)
        mod = importlib.util.module_from_spec(spec)
        loader.exec_module(mod)
        return mod
    except (Exception, SystemExit):
        deny("Refused: secret-check could not be loaded (failing closed before writing memory or case files).")


def expand_vars(p):
    home = os.environ.get("HOME", os.path.expanduser("~"))
    xdg = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
    p = p.replace("$HOME", home).replace("${HOME}", home)
    p = re.sub(r"\$\{XDG_STATE_HOME:?-([^}]*)\}", lambda _: xdg, p)
    p = p.replace("$XDG_STATE_HOME", xdg).replace("${XDG_STATE_HOME}", xdg)
    return os.path.expanduser(p)


def resolve_path(raw, base_cwd):
    p = expand_vars(raw.strip().strip("\"'"))
    if not p:
        return ""
    if not os.path.isabs(p):
        p = os.path.join(base_cwd, p)
    # os.path.realpath resolves existing symlinks, dangling symlinks, and `..` in POSIX order.
    return os.path.realpath(p)


_CLAUDE_INDEX_CACHE = {}


def claude_memory_indexes(base_cwd):
    """Finds Project memory path declarations in CLAUDE.md / CLAUDE.local.md / AGENTS.md up to the workspace root."""
    cur = resolve_path(base_cwd, os.getcwd())
    below = []
    found = []
    while cur not in _CLAUDE_INDEX_CACHE:
        own = []
        for name in ("CLAUDE.md", "CLAUDE.local.md", "AGENTS.md"):
            fp = os.path.join(cur, name)
            if os.path.isfile(fp):
                try:
                    with open(fp, encoding="utf-8", errors="replace") as fh:
                        for line in fh:
                            if len(line) > 8192:
                                continue
                            m = PROJECT_MEM_LINE_RE.match(line)
                            if m:
                                own.append(resolve_path(m.group(1), cur))
                except OSError:
                    pass
        below.append((cur, own))
        # Keep ascending past a sub-repo's .git in case a coordinated workspace root sits above it;
        # stop once we hit a workspace root or filesystem root.
        if os.path.isfile(os.path.join(cur, ".claude", "coordination.local.json")) or os.path.dirname(cur) == cur:
            break
        cur = os.path.dirname(cur)
    else:
        found = _CLAUDE_INDEX_CACHE[cur]
    for d, own in reversed(below):
        found = _CLAUDE_INDEX_CACHE[d] = own + found
    return found


def is_in_memory_dir(parent_cmp, expected_mem_dir_cmp):
    return parent_cmp == expected_mem_dir_cmp or parent_cmp == os.path.join(expected_mem_dir_cmp, "archive")


TOUCHED = set()  # the memory files is_guarded_path has seen


def is_guarded_path(raw, base_cwd, state_dir, mem_indexes):
    kind = guarded_kind(raw, base_cwd, state_dir, mem_indexes)
    if kind == "memory":
        TOUCHED.add(resolve_path(raw, base_cwd))
    return kind


def guarded_kind(raw, base_cwd, state_dir, mem_indexes):
    p = resolve_path(raw, base_cwd)
    if not p:
        return None
    p_cmp = norm_fs(p)
    if not p_cmp.endswith(".md"):
        return None
    base = os.path.basename(p_cmp)
    parent = os.path.dirname(p)
    parent_cmp = norm_fs(parent)
    parent_name = os.path.basename(parent_cmp)
    gp = os.path.dirname(parent)
    gp_cmp = norm_fs(gp)
    gp_name = os.path.basename(gp_cmp)
    state_cmp = norm_fs(state_dir)

    # Friction case stores in state dir
    for sub in ("feedback-projects", "feedback"):
        prefix = os.path.join(state_cmp, "session-orchestration", sub) + os.sep
        if p_cmp.startswith(prefix):
            return "case"

    # Project memory in state dir
    proj_prefix = os.path.join(state_cmp, "session-orchestration", "projects") + os.sep
    if p_cmp.startswith(proj_prefix):
        if base == "memory.md" or parent_name == "memory" or (parent_name == "archive" and gp_name == "memory"):
            return "memory"

    # Committed shared team memory (.claude/coordination/memory.md, memory/*.md, memory/archive/*.md)
    if (
        p_cmp.endswith("/.claude/coordination/memory.md")
        or parent_cmp.endswith("/.claude/coordination/memory")
        or parent_cmp.endswith("/.claude/coordination/memory/archive")
    ):
        return "memory"

    # Explicit Project memory: line in session's CLAUDE.md tree or target repo's CLAUDE.md tree
    all_indexes = list(mem_indexes)
    for idx in claude_memory_indexes(parent):
        if idx not in all_indexes:
            all_indexes.append(idx)
    for idx in all_indexes:
        idx_cmp = norm_fs(idx)
        if p_cmp == idx_cmp or is_in_memory_dir(parent_cmp, os.path.join(os.path.dirname(idx_cmp), "memory")):
            return "memory"

    # Standalone memory-init layout (DIR/memory.md + DIR/memory/*.md + DIR/memory/archive/*.md)
    if parent_name == "memory" and os.path.isfile(os.path.join(gp, "memory.md")):
        return "memory"
    if parent_name == "archive" and gp_name == "memory" and os.path.isfile(os.path.join(os.path.dirname(gp), "memory.md")):
        return "memory"
    if base == "memory.md":
        if os.path.isdir(os.path.join(parent, "memory")):
            return "memory"
        if os.path.isfile(p):
            try:
                with open(p, encoding="utf-8", errors="replace") as fh:
                    head = "".join(fh.readline() for _ in range(3))
                if re.search(r"^# (?:Project memory|Memory\b)", head, re.M):
                    return "memory"
            except OSError:
                pass
    return None


def added_lines(old_text, new_text):
    counts = Counter((old_text or "").splitlines())
    out = []
    for line in (new_text or "").splitlines():
        if counts[line] > 0:
            counts[line] -= 1
        else:
            out.append(line)
    return out


def topic_files(index):
    """The topic files beside an index; none for a flat memory.md, which holds the entries itself."""
    try:
        return sorted(f for f in os.listdir(os.path.join(os.path.dirname(index), "memory")) if f.endswith(".md"))
    except OSError:
        return []


def read_index(path):
    """The text of an index with topic files, else None."""
    if not os.path.isfile(path) or not topic_files(path):
        return None
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return None


def is_entry(line):
    return bool(ENTRY_RE.match(line.strip())) and not TOPIC_ROW_RE.match(line.strip())


def entries_gained(before, after):
    """How many dated entries `after` has gained. A changed or merged entry is none, nor is an old line given a date.
    shortcut: an old entry swapped for an unrelated new one is none either, compare their words if that happens."""
    added = [ln for ln in added_lines(before, after) if is_entry(ln)]
    gained = len(added)
    for ln in added_lines(after, before):
        words = ln.strip("-*+|. \t")
        dated = next((a for a in added if words and words in a), None)
        if is_entry(ln):
            gained -= 1
        elif dated:
            added.remove(dated)
            gained -= 1
    return max(gained, 0)


def where_entries_go(index):
    topics = topic_files(index)
    named = ", ".join([f for f in topics if f != "misc.md"][:20])
    return (
        f"the topic file in {os.path.join(os.path.dirname(index), 'memory')}/ whose \"Read when\" matches"
        + (f" ({named})" if named else "")
        + ("; none fits: misc.md" if "misc.md" in topics else "")
    )


def snapshot_file(state_dir, tool_use_id):
    if not re.fullmatch(r"[A-Za-z0-9_-]+", tool_use_id or ""):
        return None
    return os.path.join(state_dir, "session-orchestration", "index-watch", tool_use_id)


def snapshot_indexes(state_dir, tool_use_id, mem_indexes):
    """Keeps the text of each index a Bash command may write, for after_bash.
    shortcut: a background command's writes come after after_bash ran, check at a later hook if entries come that way."""
    snap = snapshot_file(state_dir, tool_use_id)
    if not snap or not TOUCHED:
        return
    paths = set(mem_indexes) | TOUCHED
    for p in TOUCHED:  # a topic file's index
        d = os.path.dirname(p)
        d = os.path.dirname(d) if os.path.basename(d) == "archive" else d
        paths.add(os.path.join(os.path.dirname(d), "memory.md"))
    texts = {p: text for p in paths for text in [read_index(p)] if text is not None}
    if not texts:
        return
    try:
        folder = os.path.dirname(snap)
        os.makedirs(folder, mode=0o700, exist_ok=True)
        for old in os.scandir(folder):  # left by a command that never ended
            if old.stat().st_mtime < time.time() - 86400:
                os.unlink(old.path)
        with open(snap, "w", encoding="utf-8") as fh:
            json.dump(texts, fh)
    except OSError:
        pass  # only the reminder is lost


def after_bash(snap, event):
    with open(snap, encoding="utf-8") as fh:
        before = json.load(fh)
    os.unlink(snap)
    notes = []
    for index, text in sorted(before.items()):
        gained = entries_gained(text, read_index(index) or "")
        if gained:
            notes.append(
                f"The project memory index {index} gained {gained} dated line(s) while this command ran. Every "
                f"session reads the index at its start, so entries don't go there: move the ones you added to the end of "
                f"{where_entries_go(index)}. Leave every other line as it is; if you put back entries that were there "
                "before, nothing to do."
            )
    if notes:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "additionalContext": "\n".join(notes)}}))


def simulate_edits(file_path, edits):
    """The file's text before and after the edits, so partial-line edits are scanned with full line context."""
    if not os.path.isfile(file_path):
        return None
    try:
        with open(file_path, encoding="utf-8", errors="replace") as fh:
            orig = fh.read()
    except OSError:
        return None
    cur = orig
    for old_s, new_s, replace_all in edits:
        if not old_s:
            cur = cur + (new_s or "")
        elif old_s in cur:
            if replace_all:
                cur = cur.replace(old_s, new_s or "")
            else:
                cur = cur.replace(old_s, new_s or "", 1)
        else:
            return None
    return orig, cur


def target_label(raw):
    p = raw.strip().strip("\"'")
    parts = [x for x in p.replace("\\", "/").split("/") if x]
    return "/".join(parts[-2:]) if len(parts) >= 2 else (parts[-1] if parts else "file")


def strip_shell_comments(cmd):
    """Strips unquoted shell `# ...` comments that start a word, preserving newlines."""
    out = []
    i = 0
    n = len(cmd)
    in_sq = False
    in_dq = False
    while i < n:
        ch = cmd[i]
        if in_sq:
            out.append(ch)
            if ch == "'":
                in_sq = False
            i += 1
        elif in_dq:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(cmd[i + 1])
                i += 2
            else:
                if ch == '"':
                    in_dq = False
                i += 1
        else:
            if ch == "\\" and i + 1 < n:
                out.append(ch)
                out.append(cmd[i + 1])
                i += 2
            elif ch == "'":
                in_sq = True
                out.append(ch)
                i += 1
            elif ch == '"':
                in_dq = True
                out.append(ch)
                i += 1
            elif ch == "#" and (i == 0 or cmd[i - 1] in " \t\r\n;&|()"):
                while i < n and cmd[i] != "\n":
                    i += 1
            else:
                out.append(ch)
                i += 1
    return "".join(out)


def drop_heredoc_bodies(cmd):
    out, pending = [], []
    for line in cmd.split("\n"):
        if pending:
            if line.strip() == pending[0]:
                pending.pop(0)
            continue
        out.append(line)
        pending = [m.group(2) for m in HEREDOC_RE.finditer(line)]
    return "\n".join(out)


def memory_parts(base, state_dir, mem_indexes):
    """Paths under `base` where memory or case files may sit ("" is all of it): a folder copied there is read only at these.
    shortcut: a memory folder in another place that no CLAUDE.md names is missed when a folder above it is copied over."""
    store = os.path.join(state_dir, "session-orchestration")
    known = [os.path.join(store, sub) for sub in ("feedback-projects", "feedback", "projects")]
    base_cmp = norm_fs(base).rstrip(os.sep) + os.sep
    if any(base_cmp.startswith(norm_fs(k) + os.sep) for k in known) or is_guarded_path(
        os.path.join(base, "x.md"), base, state_dir, mem_indexes
    ):
        return [""]
    for idx in mem_indexes + claude_memory_indexes(base):
        known += [idx, os.path.join(os.path.dirname(idx), "memory")]
    parts = [os.path.join(d, m) for d in ("", "coordination", ".claude/coordination", "claude", "docs/claude")
             for m in ("memory.md", "memory")]
    return parts + [k[len(base_cmp):] for k in known if norm_fs(k).startswith(base_cmp)]


def copied_files(src, base_dir, dst_dir, state_dir, mem_indexes):
    """(destination, source) for each file `cp SRC dst_dir/` may write to memory; globs and folders are expanded.
    shortcut: the first 2000 files of a folder, raise it if someone copies a larger folder into memory."""
    pat = os.path.join(base_dir, expand_vars(src))
    hits = sorted(glob_mod.glob(pat)) if any(ch in src for ch in "*?[") else []
    dst_parts = None
    out = []
    for hit in hits or [pat]:
        name = os.path.basename(hit.rstrip("/"))
        out.append((os.path.join(dst_dir, name), hit))
        if not os.path.isdir(hit):
            continue
        # `cp -r a dst` makes dst/a/…; `a/`, `a/.` or a new dst puts a's files right in dst.
        sub = os.path.realpath(os.path.join(dst_dir, name))
        dst_parts = dst_parts or memory_parts(dst_dir, state_dir, mem_indexes)
        for base, parts in ((sub, memory_parts(sub, state_dir, mem_indexes)), (dst_dir, dst_parts)):
            for part in parts:
                top = os.path.join(hit, part)
                if os.path.isfile(top):
                    out.append((os.path.join(base, part), top))
                    continue
                seen = 0
                for d, _, files in os.walk(top):
                    for f in files:
                        fp = os.path.join(d, f)
                        out.append((os.path.join(base, os.path.relpath(fp, hit)), fp))
                    seen += len(files)
                    if seen > 2000:
                        break
    return out


def lex_shell(cmd):
    cleaned = strip_shell_comments(cmd)

    def _lex(s):
        lx = shlex.shlex(s.replace("\\\n", " "), posix=True, punctuation_chars=";&|()\n<>")
        lx.commenters = ""
        lx.whitespace = " \t\r"
        lx.whitespace_split = True
        toks = []
        for t in lx:
            toks.extend(SHELL_OP_RE.findall(t) if PUNCT_RUN_RE.fullmatch(t) else [t])
        return toks

    try:
        return _lex(cleaned)
    except ValueError:
        toks = []
        for line in cleaned.splitlines():
            try:
                toks.extend(_lex(line))
                toks.append("\n")
            except ValueError:
                continue
        return toks


def strip_wrappers(words):
    wrappers = {"command", "builtin", "exec", "env", "nohup", "time", "nice", "sudo"}
    while words:
        if VAR_ASSIGN_RE.match(words[0]) and not words[0].startswith("-"):
            words.pop(0)
            continue
        b = os.path.basename(words[0])
        if b in wrappers:
            words.pop(0)
            while words and words[0].startswith("-"):
                flag = words.pop(0)
                if b == "env" and flag in ("-u", "--unset", "-C", "--chdir") and words:
                    words.pop(0)
                elif b == "sudo" and flag in ("-u", "-g", "-C", "-h", "-p", "-r", "-t", "-T", "-U") and words:
                    words.pop(0)
            continue
        break
    return words


def expand_shell_vars(token, shell_vars):
    """Expands simple tracked shell variables ($VAR / ${VAR}), returning a list of candidate strings."""
    if "$" not in token or not shell_vars:
        return [token]
    cands = [token]
    for _ in range(8):
        next_cands = []
        changed = False
        for c in cands:
            m = next((r for r in VAR_REF_RE.finditer(c) if shell_vars.get(r.group(1) or r.group(2))), None)
            if not m:
                next_cands.append(c)
                continue
            vals = shell_vars[m.group(1) or m.group(2)]
            changed = True
            for v in vals[:16]:
                next_cands.append(c[:m.start()] + v + c[m.end():])
        cands = next_cands[:32]
        if not changed:
            break
    return cands


def is_read_only_segment(words):
    if not words:
        return True
    cmd_name = os.path.basename(words[0])
    if cmd_name in READ_ONLY_CMDS:
        return True
    if cmd_name == "sed":
        return not any(
            a == "--in-place" or a.startswith("--in-place=")
            or (a.startswith("-") and not a.startswith("--") and ("i" in a[1:] or "I" in a[1:]))
            for a in words[1:]
        )
    if cmd_name == "awk":
        return not any(a == "-i" or a.startswith("--inplace") for a in words[1:])
    if cmd_name == "sort":
        return not any(a == "-o" or a.startswith("--output") for a in words[1:])
    if cmd_name == "git":
        sub = next((a for a in words[1:] if not a.startswith("-")), "")
        return sub in GIT_READ_ONLY_SUBS
    if cmd_name == "find":
        return not any(a in ("-exec", "-execdir", "-ok", "-okdir", "-delete") for a in words[1:])
    if cmd_name == "cases":
        sub = next((a for a in words[1:] if not a.startswith("-")), "")
        return sub in CASES_READ_ONLY_SUBS
    return False


def run():
    try:
        if hasattr(sys.stdin, "reconfigure"):
            sys.stdin.reconfigure(encoding="utf-8", errors="replace")
    except (OSError, ValueError):
        pass
    sc = load_checker(sys.argv[1])
    try:
        data = json.loads(sys.stdin.read())
    except ValueError:
        deny("Refused: memory-secret-guard could not parse hook input (failing closed).")

    tool = data.get("tool_name") or ""
    ti = data.get("tool_input") or {}
    cwd = data.get("cwd") or os.getcwd()
    state_dir = resolve_path(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), cwd)
    mem_indexes = claude_memory_indexes(cwd)

    def safe_label(label):
        return "memory/case file" if sc.scan_text(label) else label

    def check_and_deny(text, label):
        findings = sc.scan_text(text)
        if findings:
            kinds = ", ".join(dict.fromkeys(k for _, _, k in findings))
            deny(f"Refused: write to {safe_label(label)} looks like a secret ({kinds}). Reword without the secret and retry.")

    def check_index(fp, after):
        index = resolve_path(fp, cwd)
        before = read_index(index)
        if before is not None and entries_gained(before, after):
            deny(
                "Refused: this adds a dated entry to the project memory index, which every session reads at its start. "
                f"Append it to {where_entries_go(index)}. Topic rows, and rewording, merging (in one edit) or removing "
                "entries already in the index, pass."
            )

    if tool == "Write":
        fp = ti.get("file_path") or ""
        if is_guarded_path(fp, cwd, state_dir, mem_indexes):
            check_and_deny(os.path.basename(fp), target_label(fp))
            check_and_deny(ti.get("content") or "", target_label(fp))
            check_index(fp, ti.get("content") or "")

    elif tool == "Edit":
        fp = ti.get("file_path") or ""
        if is_guarded_path(fp, cwd, state_dir, mem_indexes):
            check_and_deny(os.path.basename(fp), target_label(fp))
            rp = resolve_path(fp, cwd)
            sim = simulate_edits(rp, [(ti.get("old_string"), ti.get("new_string"), bool(ti.get("replace_all")))])
            lines = added_lines(*(sim or (ti.get("old_string"), ti.get("new_string"))))
            if lines:
                check_and_deny("\n".join(lines), target_label(fp))
            if sim:
                check_index(fp, sim[1])

    elif tool == "MultiEdit":
        fp = ti.get("file_path") or ""
        if is_guarded_path(fp, cwd, state_dir, mem_indexes):
            check_and_deny(os.path.basename(fp), target_label(fp))
            rp = resolve_path(fp, cwd)
            ed_list = [
                (ed.get("old_string"), ed.get("new_string"), bool(ed.get("replace_all")))
                for ed in (ti.get("edits") or [])
                if isinstance(ed, dict)
            ]
            sim = simulate_edits(rp, ed_list)
            lines = added_lines(*sim) if sim else [ln for old_s, new_s, _ in ed_list for ln in added_lines(old_s, new_s)]
            if lines:
                check_and_deny("\n".join(lines), target_label(fp))
            if sim:
                check_index(fp, sim[1])

    elif tool == "Bash":
        cmd = ti.get("command") or ""
        eff_cwd = cwd
        matched_label = None
        extra_files = []
        shell_vars = {}
        prev_cwd = cwd
        dir_stack = []
        subshells = []

        def add_source_file(src, base_dir):
            for expanded in expand_shell_vars(src, shell_vars):
                if any(ch in expanded for ch in "*?["):
                    pat = expanded if os.path.isabs(expanded) else os.path.join(base_dir, expanded)
                    for hit in sorted(glob_mod.glob(pat))[:20]:
                        sp = resolve_path(hit, base_dir)
                        if os.path.isfile(sp) and sp not in extra_files:
                            extra_files.append(sp)
                else:
                    sp = resolve_path(expanded, base_dir)
                    if os.path.isfile(sp) and sp not in extra_files:
                        extra_files.append(sp)

        def check_target(raw_tgt, base_dir):
            for cand in expand_shell_vars(raw_tgt, shell_vars):
                if is_guarded_path(cand, base_dir, state_dir, mem_indexes):
                    return target_label(cand)
            return None

        # 1. Regex check for redirections (covers unlexable lines too).
        redir_re = re.compile(r"""(?:^|[\s;&|()])(?:[0-9]+|&)?>>?[|!]?\s*("(?:[^"\\]|\\.)*"|'[^']*'|[^\s;&|()<>]+)""")
        for m in redir_re.finditer(cmd):
            tgt = m.group(1)
            if tgt.startswith("&") or tgt == "/dev/null":
                continue
            lbl = check_target(tgt, eff_cwd)
            if lbl:
                matched_label = lbl
                break

        # 2. Token-level scan for shell vars, for-loops, cd/pushd, redirections, tee, cp/mv/install/ln,
        #    dd, sed/perl -i, input files, and any non-read-only command referencing a guarded path.
        toks = lex_shell(cmd)
        # Read once with heredoc bodies (`bash <<E` runs them) and once without (a script body's `cd` is no `cd` here).
        bare = drop_heredoc_bodies(cmd)
        if bare != cmd:
            toks += [RESET] + lex_shell(bare)
        seps = {RESET, ";", ";;", "&", "&&", "|", "||", "(", ")", "\n"}
        seg = []
        pipe_sources = []
        pipe_heredoc = False
        for t in toks + [";"]:
            if t in seps:
                if seg:
                    i = 0
                    words = []
                    seg_in_files = []
                    seg_guarded = False
                    seg_heredoc = pipe_heredoc or "<<" in seg
                    env_vals = []
                    while i < len(seg):
                        tok = seg[i]
                        if tok in (">", ">>", ">|", ">>!", "&>", "&>>", ">&", ">>&") or re.fullmatch(r"[0-9]+>>?[|!]?", tok):
                            if i + 1 < len(seg):
                                tgt = seg[i + 1]
                                is_fd = tok == ">&" and re.fullmatch(r"[0-9]*-?", tgt)
                                if not is_fd and not tgt.startswith("&") and tgt != "/dev/null":
                                    lbl = check_target(tgt, eff_cwd)
                                    if lbl:
                                        matched_label = matched_label or lbl
                                        seg_guarded = True
                                i += 2
                                continue
                        if tok == "<" and i + 1 < len(seg):
                            seg_in_files.append((seg[i + 1], eff_cwd))
                            i += 2
                            continue
                        if tok in ("<<", "<<<", "<&"):
                            i += 2
                            continue
                        words.append(tok)
                        i += 1

                    # Handle `for VAR in ITEMS...` header and leading `do`/`then`/`else`.
                    while words and words[0] in ("do", "then", "else", "elif", "if", "while", "until", "{", "}", "!"):
                        words.pop(0)
                    if len(words) >= 4 and words[0] == "for" and words[2] == "in":
                        vname = words[1]
                        if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", vname):
                            items = []
                            for it in words[3:]:
                                items.extend(expand_shell_vars(it, shell_vars))
                            shell_vars[vname] = items
                        words = []

                    # Record leading VAR=VAL assignments (and `export`/`local`/`readonly` VAR=VAL).
                    while words:
                        if words[0] in ("export", "local", "readonly", "declare", "typeset"):
                            rest = [a for a in words[1:] if not a.startswith("-")]
                            if rest and all(VAR_ASSIGN_RE.match(a) for a in rest):
                                for a in rest:
                                    am = VAR_ASSIGN_RE.match(a)
                                    shell_vars[am.group(1)] = expand_shell_vars(am.group(2), shell_vars)
                                words = []
                                break
                        am = VAR_ASSIGN_RE.match(words[0])
                        if am and not words[0].startswith("-"):
                            shell_vars[am.group(1)] = expand_shell_vars(am.group(2), shell_vars)
                            env_vals.append(words.pop(0))
                            continue
                        break

                    words = strip_wrappers(words)
                    if words:
                        cmd_name = os.path.basename(words[0])
                        if cmd_name in ("cd", "pushd"):
                            dest = None
                            for a in words[1:]:
                                if a.startswith("-") and a != "-":
                                    continue
                                dest = a
                                break
                            if dest == "-":
                                target_dir = prev_cwd
                            elif cmd_name == "pushd" and dest is None and dir_stack:
                                target_dir = dir_stack.pop()
                            else:
                                target_dir = expand_shell_vars(dest or os.environ.get("HOME", "~"), shell_vars)[0]
                            if cmd_name == "pushd":
                                dir_stack.append(eff_cwd)
                            prev_cwd, eff_cwd = eff_cwd, resolve_path(target_dir, eff_cwd)
                        elif cmd_name == "popd":
                            if dir_stack:
                                prev_cwd, eff_cwd = eff_cwd, dir_stack.pop()
                        elif cmd_name in ("cat", "head", "tail"):
                            for a in words[1:]:
                                if not a.startswith("-"):
                                    seg_in_files.append((a, eff_cwd))
                        elif cmd_name == "tee":
                            for a in words[1:]:
                                if not a.startswith("-"):
                                    lbl = check_target(a, eff_cwd)
                                    if lbl:
                                        matched_label = matched_label or lbl
                                        seg_guarded = True
                        elif cmd_name == "dd":
                            for a in words[1:]:
                                if a.startswith("of="):
                                    lbl = check_target(a[3:], eff_cwd)
                                    if lbl:
                                        matched_label = matched_label or lbl
                                        seg_guarded = True
                                elif a.startswith("if="):
                                    seg_in_files.append((a[3:], eff_cwd))
                        elif cmd_name in ("cp", "mv", "install", "ln", "rsync", "uniq"):
                            tdir = None
                            ops = []
                            j = 1
                            while j < len(words):
                                a = words[j]
                                if cmd_name != "rsync" and a in ("-t", "--target-directory") and j + 1 < len(words):
                                    tdir = words[j + 1]
                                    j += 2
                                    continue
                                if a.startswith("--target-directory="):
                                    tdir = a.split("=", 1)[1]
                                    j += 1
                                    continue
                                if a == "--":
                                    ops.extend(words[j + 1:])
                                    break
                                if not a.startswith("-"):
                                    ops.append(a)
                                j += 1
                            if tdir is not None:
                                srcs, dst = ops, tdir
                            elif len(ops) >= 2:
                                srcs, dst = ops[:-1], ops[-1]
                            else:
                                srcs, dst = [], None
                            if dst is not None:
                                for dst_exp in expand_shell_vars(dst, shell_vars):
                                    dst_resolved = resolve_path(dst_exp, eff_cwd)
                                    src_exps = [s for src in srcs for s in expand_shell_vars(src, shell_vars)]
                                    if dst_exp.endswith("/") or os.path.isdir(dst_resolved) or any(
                                        os.path.isdir(resolve_path(s, eff_cwd)) for s in src_exps
                                    ):
                                        for src_exp in src_exps:
                                            for cand, src_file in copied_files(
                                                src_exp, eff_cwd, dst_resolved, state_dir, mem_indexes
                                            ):
                                                if is_guarded_path(cand, eff_cwd, state_dir, mem_indexes):
                                                    matched_label = matched_label or target_label(cand)
                                                    seg_guarded = True
                                                    sp = os.path.realpath(src_file)
                                                    if os.path.isfile(sp) and sp not in extra_files:
                                                        extra_files.append(sp)
                                    elif is_guarded_path(dst_exp, eff_cwd, state_dir, mem_indexes):
                                        matched_label = matched_label or target_label(dst_exp)
                                        seg_guarded = True
                                        for src in srcs:
                                            add_source_file(src, eff_cwd)
                        elif cmd_name in ("sed", "perl"):
                            has_i = any(
                                a == "--in-place" or a.startswith("--in-place=")
                                or (a.startswith("-") and not a.startswith("--") and ("i" in a[1:] or (cmd_name == "sed" and "I" in a[1:])))
                                for a in words[1:]
                            )
                            if has_i:
                                for a in words[1:]:
                                    if not a.startswith("-"):
                                        lbl = check_target(a, eff_cwd)
                                        if lbl:
                                            matched_label = matched_label or lbl
                                            seg_guarded = True

                        # Catch-all for any non-read-only command (patch, ed, python3 -c, node -e, etc.):
                        # if any argument or embedded `.md` path resolves to a guarded file, scan the whole command.
                        if not seg_guarded and not is_read_only_segment(words):
                            args = env_vals + words[1:]
                            if seg_heredoc:
                                args += EMBEDDED_MD_RE.findall(cmd.split("<<", 1)[1])
                            for a in args:
                                for cand in expand_shell_vars(a, shell_vars):
                                    to_check = [cand]
                                    if "=" in cand:
                                        to_check.append(cand.split("=", 1)[1])
                                    to_check.extend(EMBEDDED_MD_RE.findall(cand))
                                    for p_cand in to_check:
                                        if is_guarded_path(p_cand, eff_cwd, state_dir, mem_indexes):
                                            matched_label = matched_label or target_label(p_cand)
                                            seg_guarded = True
                                            break
                                    if seg_guarded:
                                        break
                                if seg_guarded:
                                    break

                    if seg_guarded:
                        for sf, bd in seg_in_files + pipe_sources:
                            add_source_file(sf, bd)
                    if t == "|":
                        pipe_sources.extend(seg_in_files)
                    else:
                        pipe_sources = []
                    pipe_heredoc = t == "|" and seg_heredoc
                seg = []
                if t == "(":
                    subshells.append((eff_cwd, prev_cwd, list(dir_stack)))
                elif t == ")" and subshells:
                    eff_cwd, prev_cwd, dir_stack = subshells.pop()
                elif t == RESET:
                    eff_cwd = prev_cwd = cwd
                    dir_stack, subshells, pipe_sources, pipe_heredoc = [], [], [], False
                    shell_vars.clear()
            else:
                seg.append(t)

        if matched_label:
            check_and_deny(cmd, matched_label)
            for sp in extra_files:
                try:
                    with open(sp, encoding="utf-8", errors="replace") as fh:
                        check_and_deny(fh.read(), matched_label)
                except OSError:
                    deny(f"Refused: source file for write to {safe_label(matched_label)} could not be read (failing closed).")
        snapshot_indexes(state_dir, data.get("tool_use_id"), mem_indexes)


def main():
    if sys.argv[1] == "after":
        return after_bash(*sys.argv[2:4])
    try:
        run()
    except SystemExit:
        raise
    except Exception:
        deny("Refused: memory-secret-guard encountered an error (failing closed before writing memory or case files).")


if __name__ == "__main__":
    main()
