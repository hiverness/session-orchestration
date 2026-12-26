#!/usr/bin/env python3
"""PreToolUse secret guard for project memory and friction case writes (called by memory-secret-guard.sh)."""
from collections import Counter
import importlib.machinery
import importlib.util
import json
import os
import re
import shlex
import sys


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
    except Exception:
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


def claude_memory_indexes(base_cwd):
    """Finds Project memory path declarations in CLAUDE.md / CLAUDE.local.md / AGENTS.md up to the workspace root."""
    indexes = []
    d = resolve_path(base_cwd, os.getcwd())
    rx = re.compile(r"^[^`]*[Pp]roject memory[^`]*:\s*`([^`]+)`", re.M)
    while True:
        for name in ("CLAUDE.md", "CLAUDE.local.md", "AGENTS.md"):
            fp = os.path.join(d, name)
            if os.path.isfile(fp):
                try:
                    with open(fp, encoding="utf-8", errors="replace") as fh:
                        for m in rx.finditer(fh.read()):
                            indexes.append(resolve_path(m.group(1), d))
                except OSError:
                    pass
        # Keep ascending past a sub-repo's .git in case a coordinated workspace root sits above it;
        # stop once we hit a workspace root or filesystem root.
        if os.path.isfile(os.path.join(d, ".claude", "coordination.local.json")) or os.path.dirname(d) == d:
            break
        d = os.path.dirname(d)
    return indexes


def is_in_memory_dir(parent, expected_mem_dir):
    return parent == expected_mem_dir or parent == os.path.join(expected_mem_dir, "archive")


def is_guarded_path(raw, base_cwd, state_dir, mem_indexes):
    p = resolve_path(raw, base_cwd)
    if not p or not p.endswith(".md"):
        return None
    base = os.path.basename(p)
    parent = os.path.dirname(p)
    parent_name = os.path.basename(parent)
    gp = os.path.dirname(parent)
    gp_name = os.path.basename(gp)

    # Friction case stores in state dir
    for sub in ("feedback-projects", "feedback"):
        prefix = os.path.join(state_dir, "session-orchestration", sub) + os.sep
        if p.startswith(prefix):
            return "case"

    # Project memory in state dir
    proj_prefix = os.path.join(state_dir, "session-orchestration", "projects") + os.sep
    if p.startswith(proj_prefix):
        if base == "memory.md" or parent_name == "memory" or (parent_name == "archive" and gp_name == "memory"):
            return "memory"

    # Committed shared team memory (.claude/coordination/memory.md, memory/*.md, memory/archive/*.md)
    if (
        p.endswith("/.claude/coordination/memory.md")
        or parent.endswith("/.claude/coordination/memory")
        or parent.endswith("/.claude/coordination/memory/archive")
    ):
        return "memory"

    # Explicit Project memory: line in CLAUDE.md / CLAUDE.local.md / AGENTS.md
    for idx in mem_indexes:
        if p == idx or is_in_memory_dir(parent, os.path.join(os.path.dirname(idx), "memory")):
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


def simulate_edits(file_path, edits):
    """Applies edits to the existing file in memory so partial-line edits are scanned with full line context."""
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
    return added_lines(orig, cur)


def target_label(raw):
    p = raw.strip().strip("\"'")
    parts = [x for x in p.replace("\\", "/").split("/") if x]
    return "/".join(parts[-2:]) if len(parts) >= 2 else (parts[-1] if parts else "file")


def lex_shell(cmd):
    def _lex(s):
        lx = shlex.shlex(s.replace("\\\n", " "), posix=True, punctuation_chars=";&|()\n<>")
        lx.whitespace = " \t\r"
        lx.whitespace_split = True
        return list(lx)

    try:
        return _lex(cmd)
    except ValueError:
        toks = []
        for line in cmd.splitlines():
            try:
                toks.extend(_lex(line))
                toks.append("\n")
            except ValueError:
                continue
        return toks


def strip_wrappers(words):
    wrappers = {"command", "builtin", "exec", "env", "nohup", "time", "nice"}
    while words:
        if "=" in words[0] and not words[0].startswith("-"):
            words.pop(0)
            continue
        b = os.path.basename(words[0])
        if b in wrappers:
            words.pop(0)
            # Skip wrapper flags (e.g. env -i, env -u VAR)
            while words and words[0].startswith("-"):
                flag = words.pop(0)
                if b == "env" and flag in ("-u", "--unset", "-C", "--chdir") and words:
                    words.pop(0)
            continue
        break
    return words


def run():
    if hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8", errors="replace")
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

    def check_and_deny(text, label):
        findings = sc.scan_text(text)
        if findings:
            kinds = ", ".join(dict.fromkeys(k for _, _, k in findings))
            deny(f"Refused: write to {label} looks like a secret ({kinds}). Reword without the secret and retry.")

    if tool == "Write":
        fp = ti.get("file_path") or ""
        if is_guarded_path(fp, cwd, state_dir, mem_indexes):
            check_and_deny(ti.get("content") or "", target_label(fp))

    elif tool == "Edit":
        fp = ti.get("file_path") or ""
        if is_guarded_path(fp, cwd, state_dir, mem_indexes):
            rp = resolve_path(fp, cwd)
            lines = simulate_edits(rp, [(ti.get("old_string"), ti.get("new_string"), bool(ti.get("replace_all")))])
            if lines is None:
                lines = added_lines(ti.get("old_string"), ti.get("new_string"))
            if lines:
                check_and_deny("\n".join(lines), target_label(fp))

    elif tool == "MultiEdit":
        fp = ti.get("file_path") or ""
        if is_guarded_path(fp, cwd, state_dir, mem_indexes):
            rp = resolve_path(fp, cwd)
            ed_list = [
                (ed.get("old_string"), ed.get("new_string"), bool(ed.get("replace_all")))
                for ed in (ti.get("edits") or [])
                if isinstance(ed, dict)
            ]
            lines = simulate_edits(rp, ed_list)
            if lines is None:
                lines = []
                for old_s, new_s, _ in ed_list:
                    lines.extend(added_lines(old_s, new_s))
            if lines:
                check_and_deny("\n".join(lines), target_label(fp))

    elif tool == "Bash":
        cmd = ti.get("command") or ""
        eff_cwd = cwd
        matched_label = None
        extra_files = []

        def add_source_file(src, base_dir):
            sp = resolve_path(src, base_dir)
            if os.path.isfile(sp) and sp not in extra_files:
                extra_files.append(sp)

        # 1. Regex check for redirections (covers unlexable lines too).
        redir_re = re.compile(r"""(?:^|[\s;&|()])(?:[0-9]+|&)?>>?[|!]?\s*("(?:[^"\\]|\\.)*"|'[^']*'|[^\s;&|()<>]+)""")
        for m in redir_re.finditer(cmd):
            tgt = m.group(1)
            if tgt.startswith("&") or tgt == "/dev/null":
                continue
            if is_guarded_path(tgt, eff_cwd, state_dir, mem_indexes):
                matched_label = target_label(tgt)
                break

        # 2. Token-level scan for cd, redirections, tee, cp, mv, sed -i, perl -i, and input files (< / cat).
        toks = lex_shell(cmd)
        seps = {";", "&", "&&", "|", "||", "(", ")", "\n"}
        seg = []
        pipe_sources = []
        for t in toks + [";"]:
            if t in seps:
                if seg:
                    i = 0
                    words = []
                    seg_in_files = []
                    seg_guarded = False
                    while i < len(seg):
                        tok = seg[i]
                        if tok in (">", ">>", ">|", ">>!", "&>", "&>>") or re.fullmatch(r"[0-9]+>>?[|!]?", tok):
                            if i + 1 < len(seg):
                                tgt = seg[i + 1]
                                if not tgt.startswith("&") and tgt != "/dev/null":
                                    if is_guarded_path(tgt, eff_cwd, state_dir, mem_indexes):
                                        matched_label = matched_label or target_label(tgt)
                                        seg_guarded = True
                                i += 2
                                continue
                        if tok == "<" and i + 1 < len(seg):
                            seg_in_files.append((seg[i + 1], eff_cwd))
                            i += 2
                            continue
                        if tok in ("<<", "<<<", "<&", ">&"):
                            i += 2
                            continue
                        words.append(tok)
                        i += 1

                    words = strip_wrappers(words)
                    if words:
                        cmd_name = os.path.basename(words[0])
                        if cmd_name == "cd":
                            dest = None
                            for a in words[1:]:
                                if a in ("-L", "-P", "--"):
                                    continue
                                if a.startswith("-"):
                                    continue
                                dest = a
                                break
                            eff_cwd = resolve_path(dest or os.environ.get("HOME", "~"), eff_cwd)
                        elif cmd_name in ("cat", "head", "tail"):
                            for a in words[1:]:
                                if not a.startswith("-"):
                                    seg_in_files.append((a, eff_cwd))
                        elif cmd_name == "tee":
                            for a in words[1:]:
                                if not a.startswith("-") and is_guarded_path(a, eff_cwd, state_dir, mem_indexes):
                                    matched_label = matched_label or target_label(a)
                                    seg_guarded = True
                        elif cmd_name in ("cp", "mv"):
                            tdir = None
                            ops = []
                            j = 1
                            while j < len(words):
                                a = words[j]
                                if a in ("-t", "--target-directory") and j + 1 < len(words):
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
                                dst_resolved = resolve_path(dst, eff_cwd)
                                if dst.endswith("/") or os.path.isdir(dst_resolved):
                                    for src in srcs:
                                        cand = os.path.join(dst_resolved, os.path.basename(src.rstrip("/")))
                                        if is_guarded_path(cand, eff_cwd, state_dir, mem_indexes):
                                            matched_label = matched_label or target_label(cand)
                                            seg_guarded = True
                                            add_source_file(src, eff_cwd)
                                elif is_guarded_path(dst, eff_cwd, state_dir, mem_indexes):
                                    matched_label = matched_label or target_label(dst)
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
                                    if not a.startswith("-") and is_guarded_path(a, eff_cwd, state_dir, mem_indexes):
                                        matched_label = matched_label or target_label(a)
                                        seg_guarded = True

                    if seg_guarded:
                        for sf, bd in seg_in_files + pipe_sources:
                            add_source_file(sf, bd)
                    if t == "|":
                        pipe_sources.extend(seg_in_files)
                    else:
                        pipe_sources = []
                seg = []
            else:
                seg.append(t)

        if matched_label:
            check_and_deny(cmd, matched_label)
            for sp in extra_files:
                try:
                    with open(sp, encoding="utf-8", errors="replace") as fh:
                        check_and_deny(fh.read(), matched_label)
                except OSError:
                    pass


def main():
    try:
        run()
    except SystemExit:
        raise
    except Exception:
        deny("Refused: memory-secret-guard encountered an error (failing closed before writing memory or case files).")


if __name__ == "__main__":
    main()
