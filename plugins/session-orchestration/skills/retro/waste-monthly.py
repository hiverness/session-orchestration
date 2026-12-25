#!/usr/bin/env python3 -I
"""The monthly waste run: waste-batch.py's build, send, fetch and report as one unattended command. `retro-run --waste`
calls it with the person's config; nothing here reads config.

usage: python3 -I waste-monthly.py run DIR --cap DOLLARS --allow FOLDER [--allow FOLDER ...] [--now] [--dry-run]
       python3 -I waste-monthly.py status DIR
       python3 -I waste-monthly.py adopt DIR OLD   records OLD, a batch folder made by hand, as the last run
run: a no-op until a month after the last run (--now skips that); then builds DIR/<N>/ from the sessions since the last
finished run (none: 30 days), sends it, waits up to an hour and writes DIR-<N>.md and .html beside DIR. A run already
sent is only picked up, never sent again. --dry-run builds into DIR/dry-run and sends nothing.
It sends nothing with no --allow or no --cap, or when the estimate is over the cap. Only sessions of the allowed folders
go; one stays back when a folder it ran in, a tool call or its excerpt points at another project (Guard), or its
excerpt matches a line of ${XDG_CONFIG_HOME:-~/.config}/waste-hold (one regex per line). DIR/<N>/held.tsv says why.
"""
import collections, contextlib, datetime as dt, fcntl, glob, importlib.util, io, json, os, re, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import retro  # noqa: E402
spec = importlib.util.spec_from_file_location("waste_batch", os.path.join(HERE, "waste-batch.py"))
wb = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wb)

WAIT, POLL = 3600, 60   # seconds a call waits for the results, and between looks
RETRY = 7 * 86400       # a run stopped after its build is built again this much later, or once its settings change
HOME = retro.HOME
CONFIG = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
iso = lambda t: dt.datetime.fromtimestamp(t, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
epoch = lambda s: retro.P(s).timestamp()
enc = lambda p: re.sub(r"[^A-Za-z0-9]", "-", p)

# At a command's start, so prose in a commit message or a search pattern doesn't count.
AT = r"(?:^|[;&|(\n]\s*|\b(?:then|do)\s+)(?:rtk (?:proxy )?|timeout \S+ |until |while |! )*"
GIT = AT + r"git (?:-C \S+ |-c \S+ )*"
COUNTS = {"prs": re.compile(AT + r"gh pr create"),
          "rebases": re.compile(GIT + r"(?:rebase (?!--(?:continue|abort|skip))|pull [^\n;&|]*--rebase)|" + AT + r"gh pr update-branch"),
          "force-pushes": re.compile(GIT + r"push\b[^\n;&|]*(?:--force|\s-f\b)"),
          "CI watches": re.compile(AT + r"(?:gh pr checks[^\n;&|]*--watch|gh run watch|(?:\S*/)?swarm land\b|\S*session-status --land\b)"
                                   r"|(?:until|while)\b[^\n]*gh (?:pr (?:checks|view)|run (?:list|view))")}
TYPES = ["wasted_turns", "rework", "stall", "re_review", "other"]


def rows(f, subagents=False):
    """Transcript F's lines, its subagents' too when asked."""
    for g in [f] + (sorted(glob.glob(f"{f[:-6]}/subagents/**/*.jsonl", recursive=True)) if subagents else []):
        yield from (o for _, o in retro.lines(g) if isinstance(o, dict))


def calls(f, subagents=False):
    """(line, input) of transcript F's tool calls, its subagents' too when asked."""
    for o in rows(f, subagents):
        c = (o.get("message") or {}).get("content") if o.get("type") == "assistant" else None
        for b in c if isinstance(c, list) else []:
            if isinstance(b, dict) and b.get("type") == "tool_use":
                i = b.get("input") or {}
                yield o, i if isinstance(i, dict) else {"input": i}


def count(f):
    """F's own rebases, pushes, CI watches and PRs opened inside the window, a command counted once per kind."""
    n = collections.Counter()
    for o, i in calls(f):
        if not o.get("isSidechain") and not retro.out_of(o.get("timestamp") or ""):
            n.update(k for k, rx in COUNTS.items() if rx.search(str(i.get("command") or "")))
    return n


def strings(v):
    if isinstance(v, str):
        yield v
    elif isinstance(v, (dict, list)):
        for x in v.values() if isinstance(v, dict) else v:
            yield from strings(x)


class Guard:
    """Which sessions may go. A path under the home and outside ALLOW is another project's, except a dot folder's
    (unless it is a repo Claude Code ran in, as ~/.dotfiles), ~/Library's and a parent folder of ALLOW named by itself, unless the call searches through it. A name is another
    project's when Claude Code ran in it on this machine (transcripts and .claude.json) outside ALLOW, when it is a repo
    beside one of those (cloned), or a folder above one; a name that is an ordinary word (WORDS, COMMON) counts only in
    a path or as OWNER/REPO."""
    # shortcut: the usual tools; another way to read a whole parent folder (a script's own walk) isn't seen, only its command would go
    ARGS = r"""\s(?:(?:'[^']*'|"[^"]*"|\\.|[^\n;&|'"\\])*\s)?"""
    DEEP = re.compile(rf"(?<![\w./-])(?:/[\w./-]*/)?(?:(?:find|rg|ag|ack|fd|tree|rsync|tar|zip|ditto|du)\s|(?:[ef]?grep|cp|scp){ARGS}(?:-[a-zA-Z]*[rR]|--recursive)"
                      rf"|cp{ARGS}(?:-[a-zA-Z]*a|--archive)|ls{ARGS}-[a-zA-Z]*R)"
                      r"|(?<![^\s/\"'])\*")   # or `cat *`, `cat ~/work/*`
    WORDS = "/usr/share/dict/words"   # missing (many Linuxes): every name counts anywhere, so more stays back
    COMMON = set(""".github admin api app applications apps assets auth backend bin build cli client cmd coding common config configs core data db demo deploy
        desktop dev dist documents downloads docker docs dotfiles e2e env examples frontend github gitlab infra internal lib libs login main misc mobile node
        ops packages plugin plugins proto python repo repos repositories sandbox scripts sdk server shared site sql src test tests tmp
        tools types ui utils vendor web website workspace workspaces worktrees www""".split())   # technical words a dictionary lacks
    TOOLS = set("""android angular ansible chatgpt chrome claude codex crypto cursor django docker eslint fastapi flask gemini golang gradle grafana
        graphql homebrew ios java javascript jenkins jest kafka kotlin kubernetes langchain laravel linux macos mongo mongodb
        mysql nestjs nextjs nginx numpy openai pandas playwright postgres prometheus pytest python pytorch rails react redis
        ruby rust slack spring sqlite svelte swift tailwind telegram terraform typescript ubuntu vite vscode webpack windows
        wordpress xcode""".split())   # what a project's name often starts with: claude-notes isn't "claude"

    def __init__(self, allow):
        self.roots = sorted({q for a in allow for q in (os.path.abspath(a), os.path.realpath(a))} |
                            {r for a in allow for r in retro.former_roots(os.path.realpath(a))})
        homes = {HOME, os.path.realpath(HOME)}
        if bad := [r for r in self.roots if any(h == r or h.startswith(r.rstrip("/") + "/") for h in homes)]:
            sys.exit(f"nothing sent: {bad[0]} holds the whole home folder: name the projects' own folders")
        self.homes = sorted(homes, key=len, reverse=True)
        own = {part.lower() for r in self.roots for part in r.split("/")}
        self.tops = list(self.roots)
        self.roots += self.worktrees()
        self.filters = [retro.project_filter(r) for r in self.roots]
        self.others = self.known()
        self.others |= self.cloned()
        slugs, mine = self.slugs(self.others), self.slugs(self.roots)
        slugs -= mine
        self.repos = own | {x.split("/")[1] for x in mine}
        self.cut = lambda x: any(y.startswith(x) for y in slugs) and not any(y.startswith(x) for y in mine)
        self.slug = re.compile(r"(?<![\w.-])(?:" + "|".join(map(re.escape, sorted(slugs))) + r")(?![\w-])", re.I) if slugs else None
        owners = "|".join(re.escape(x) for x in sorted({x.split("/")[0] for x in mine}))
        self.owned = re.compile(rf"(?:\b(?:github|gitlab|bitbucket)\.\w+[:/]|\brepos/|(?<!\S)(?:-R|--repo)[ =]?[\"']?|\bgh repo [\w-]+ (?:-\S+ )*[\"']?)(?:{owners})/([\w.-]+)", re.I) if owners else None
        # shortcut: a one- or two-letter project name is only caught by its path, as text it would match everything
        names = {n for p in self.others if len(n := os.path.basename(p)) > 2 and n.lower() not in own}
        words = {w.strip().lower() for w in open(self.WORDS, errors="replace")} if os.path.isfile(self.WORDS) else set()
        plain = words | self.COMMON
        plain |= {w + "s" for w in plain if len(w) > 3}   # a dictionary has "client" alone; POS is no plural of "po"
        # a client's folder above its repos (~/clients/globex/site); a host's (~/go/src/github.com) is no name
        above = {n for p in self.others for h in self.homes if p.startswith(h + "/") for n in p[len(h) + 1:].split("/")[:-1]}
        # its first word alone, "as in globex" for globex-crm, unless it is a word, a tool's name or in an allowed repo's own files
        ours = {x for n in own for x in re.split(r"[-_. ]+", n)}
        above = {n for n in above if len(n) > 2 and "." not in n and n.lower() not in own}
        firsts = {q[0] for n in names | above if len(q := re.split(r"[-_. ]+", n.strip("-_. "))) > 1 and q[0].lower() not in ours | self.COMMON | self.TOOLS}
        weak = {w for w in firsts if len(w) < 4 or w.lower() in plain or any(
            subprocess.run(["git", "-C", r, "grep", "-qiwF", "-e", w], capture_output=True).returncode == 0 for r in self.roots if os.path.isdir(r))}
        names |= firsts - weak | above
        self.plain = sorted(n for n in names if n.strip("-_. ").lower() in plain)
        names -= set(self.plain)
        self.plain = [n for n in self.plain if n not in above or n.lower() not in self.COMMON]
        self.weak = sorted(weak - names - set(self.plain))
        # acme-crm is acme_crm, acmeCrm and "acme crm" too, but side-project isn't "side project"; globex is in globexApi and globex2
        parts = [re.split(r"[-_. ]+", n.strip("-_. ")) for n in sorted(names, key=len, reverse=True)]
        self.spaced = [" ".join(q) for q in parts if len(q) > 1 and all(x.lower() in plain for x in q)]
        alt = "|".join(("[-_.]?" if all(x.lower() in plain for x in q) else "[-_. ]?").join(map(re.escape, q)) for q in parts)
        self.names = re.compile(rf"(?-i:(?<![^\W_])|(?<=[a-z0-9])(?=[A-Z]))(?:{alt})(?-i:(?![a-z]))", re.I) if alt else None
        h = "|".join(re.escape(x) for x in self.homes)
        self.quoted = re.compile(rf"((?:\$|{h})[\w{{}}/.-]*)[\"'](?=/)")
        self.path = re.compile(rf"(?:(?<![\w.~/-])~|\$HOME\b|\$\{{HOME\}}|(?:{h})(?![\w.-]))/+([^\s\"'`;|&<>()\\,]+)")
        self.coded = re.compile("(?:" + "|".join(re.escape(enc(x)) for x in self.homes) + r"|(?<![\w~])~)-(?=[\w-]*[A-Za-z])([\w-]+…?)")
        # an allowed folder's own mentions go first: its path may hold a space, which would end the path early
        rel = {os.path.relpath(r, x) for r in self.roots for x in self.homes if r.startswith(x + "/")}
        self.own = re.compile(rf"(?:~|\$HOME|\$\{{HOME\}}|{h})/+(?:" + "|".join(re.escape(r) for r in sorted(rel, key=len, reverse=True))
                              + r")(?![\w.-])(?!\S*/\.\.(?![\w.-]))") if rel else None
        self.hold = []
        p = os.path.join(CONFIG, "waste-hold")
        for l in open(p) if os.path.isfile(p) else []:
            if l.strip() and not l.startswith("#"):
                try:
                    self.hold.append(re.compile(l.strip(), re.I))
                except re.error as e:
                    sys.exit(f"nothing sent: a line of {p} isn't a Python regex ({e})")

    def inside(self, p, roots=None):
        return any(p == r or p.startswith(r.rstrip("/") + "/") for r in (self.roots if roots is None else roots))

    def holds(self, p):
        """Whether folder P is an allowed folder or a parent of one. A worktree's parent isn't: it may lie in another project."""
        return any(self.inside(r, [p]) for r in self.tops)

    def worktrees(self):
        """The allowed repos' worktrees elsewhere: the same project. One removed by hand stays listed until a prune, so a
        folder there now counts only when it points back."""
        out = []
        for g in (g for r in self.roots for g in glob.glob(f"{glob.escape(r)}/.git/worktrees/*/gitdir")):
            dot = open(g, errors="replace").read().strip()
            back = ""
            with contextlib.suppress(OSError):
                back = open(dot, errors="replace").read().strip().removeprefix("gitdir: ")
            w = os.path.dirname(dot)
            if w.startswith("/") and not self.inside(w) and (not os.path.exists(w) or back and os.path.realpath(back) == os.path.realpath(os.path.dirname(g))):
                out.append(w)
        return out

    def known(self):
        """The folders of every other project Claude Code has run in here: a git root (in a repo that also holds an
        allowed folder: the topmost folder that doesn't), else the folder itself."""
        cwds = {retro.first_cwd(f) for r in retro.roots() for f in glob.glob(f"{r}/*/*.jsonl")}
        for p in {os.path.join(HOME, ".claude.json"), *glob.glob(f"{HOME}/.claude*/.claude.json"),
                  os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or HOME, ".claude.json")}:
            if os.path.isfile(p):
                with contextlib.suppress(ValueError, AttributeError):   # half-written: the transcripts still name them
                    cwds |= set(json.load(open(p, errors="replace")).get("projects") or {})
        out = set()
        for c in cwds - {None}:
            c = re.split(r"/\.(?:claude/)?worktrees/", c)[0].rstrip("/")
            top = c
            while top not in self.homes and top.count("/") > 1 and not os.path.exists(os.path.join(top, ".git")):
                top = os.path.dirname(top)
            if os.path.exists(os.path.join(top, ".git")) and top not in self.homes:
                while top != c and self.holds(top):
                    top = os.path.join(top, c[len(top) + 1:].split("/")[0])
                c = top
            if c and not self.inside(c) and not any(self.inside(x, [c]) for x in self.tops + self.homes) \
                    and (c.startswith(tuple(h + "/" for h in self.homes)) or not re.match(r"(?:/private)?/(?:tmp|var/folders)(?:/|$)", c)) \
                    and (not any(c.startswith(h + "/.") for h in self.homes)   # a tool's own folder, a scratch one
                         or os.path.dirname(c) in self.homes and not os.path.basename(c).startswith(".claude") and os.path.exists(os.path.join(c, ".git"))):
                out.add(c)
        return out

    def cloned(self):
        """The repos no session ran in: those right in the home, and up to five folders down in its folders that hold a
        known project."""
        out = {p for h in self.homes for g in glob.glob(f"{glob.escape(h)}/*/.git") if not self.inside(p := os.path.dirname(g)) and not self.holds(p)}

        def unread(e):
            if e.filename == top and isinstance(e, PermissionError):   # launchd's, where a terminal may read it
                sys.exit(f"nothing sent: {top} can't be listed, so its projects' names aren't known (macOS: Files and Folders access)")
        for top in {f"{h}/{p[len(h) + 1:].split('/')[0]}" for p in self.others | set(self.roots) for h in self.homes if p.startswith(h + "/")}:
            for d, subs, files in os.walk(top, onerror=unread):
                git = ".git" in subs or ".git" in files   # a file in a worktree and a submodule
                if self.inside(d) or d.count("/") - top.count("/") > 4 or git and not self.holds(d):
                    if git and not self.inside(d) and not self.holds(d):
                        out.add(d)
                    subs[:] = []
                subs[:] = [x for x in subs if not x.startswith(".") and x not in ("node_modules", "Library") and not (x == "pkg" and d.endswith("/go"))]
        return out

    def slugs(self, folders):
        """The OWNER/REPO, in lower case, of every remote of the repos FOLDERS."""
        out = set()
        for f in filter(os.path.isdir, folders):   # git finds it from a subfolder or a worktree too
            urls = subprocess.run(["git", "-C", f, "config", "--local", "--get-regexp", r"^remote\..*\.url$"], capture_output=True, text=True, errors="replace").stdout
            out |= {m.lower() for m in re.findall(r"[:/]([\w.-]+/[\w.-]+?)(?:\.git)?/?$", urls, re.M)}
        return out

    def ups(self, s, cwd):
        """The ../ paths of command S, each from the folder the command's own cd has reached by then."""
        at, seen, shells, dirs = [cwd], [cwd], [], []
        for m in re.finditer(r"(?P<open>\()|(?P<close>\))|(?P<pop>(?:^|(?<=[;&|(\n]))[ \t]*popd\b)"
                             r"|(?:^|(?<=[;&|(\n{])|\b(?:then|do|else)\b)[ \t]*(?P<cd>cd|pushd)[ \t]+[\"']?(?P<to>[^\s\"'`;|&<>()\\,]*)"
                             r"|(?<![\w./-])(?P<up>(?:[\w.-]+/)*\.\.(?!\.)(?:/[^\s\"'`;|&<>()\\,]*)?)", s):
            if m["up"]:
                yield from (os.path.join(b, m["up"]) for b in at)
            elif m["open"]:
                shells.append(at)
            elif m["close"]:   # a subshell's cd ends with it
                at = shells.pop() if shells else at
            elif m["pop"]:
                at = dirs.pop() if dirs else seen
            else:
                to = re.sub(r"^(?:~|\$HOME|\$\{HOME\})(?=/|$)", lambda _: HOME, m["to"] or "$")
                new = [] if to[0] in "$~-" or "$" in to else [os.path.normpath(os.path.join(b, to)) for b in at]
                if ".." in to.split("/"):
                    yield from new
                if m["cd"] == "pushd":
                    dirs.append(at)
                # shortcut: 99 folders, the likeliest first; more only after a long row of cds that may not have run
                seen = list(dict.fromkeys(seen + new))[:99]
                at = list(dict.fromkeys((at if s[:m.start("cd")].rstrip().endswith(("||", "{", "then", "do", "else")) else []) + new))[:99] if new else seen

    def outside(self, p):
        """Whether absolute path P is another project's."""
        cut = p.endswith("…")   # clipped: another project's unless it can still lead to an allowed folder
        p = os.path.normpath(p.rstrip("….:*]}"))
        if self.inside(p) or any(r == p or r.startswith(p if cut else p + "/") for r in self.tops):
            return False
        if self.inside(p, self.others) or re.match(r"/(?:Volumes|mnt|media/[^/]+)/", p):
            return True
        rel = next((p[len(h) + 1:] for h in self.homes if p.startswith(h + "/")), "")
        return bool(rel) and not rel.startswith((".", "go/pkg/")) and rel.split("/")[0] != "Library" and not (cut and "Library".startswith(rel))

    def near(self, p):
        """Whether P, a path whose start is a guess, is another project's: one known, or in a folder that is there."""
        p = os.path.normpath(p.rstrip("*….:]}"))
        if not self.outside(p) or self.inside(p, self.others):
            return self.outside(p)
        while not self.holds(os.path.dirname(p)):
            p = os.path.dirname(p)
        return os.path.exists(p)

    def matches(self, p):
        try:
            return glob.glob(p)
        except ValueError:   # half an emoji, a null byte: can't be looked up, so judged as it is
            return [p]

    def points(self, s, cwd=None, shell=False, prose=False):
        """What in text S points at another project: ("path" or "name", the match), None for nothing. CWD resolves its
        ../ paths; SHELL: S is a command or a call's path fields, whose plain relative paths count too; PROSE: S is
        text, whose ../ paths may start from another folder."""
        if shell:
            s = self.quoted.sub(r"\1", s.replace("$(pwd)", "$PWD"))   # "$HOME"/work is $HOME/work
            s = re.sub(r"\$\(dirname\s+\"?\$\{?PWD\}?\"?\)|\$\{PWD%/\*\}", "$PWD/..", s)
            s = re.sub(r"\$(?:PWD\b|\{PWD\})(?=/\.\.)", lambda _: cwd or "/", s)
        t = self.own.sub(" ", s) if self.own else s
        found = [os.path.join(HOME, m) for m in self.path.findall(t)]
        found += re.findall(r"(?<![\w.~$}/*-])/[^\s\"'`;|&<>()\\,]+", t)
        if cwd:
            up = self.ups(s if shell else re.sub(r"\b(?:cd|pushd|popd)\b", "", t), cwd)
            found += [p for p in up if self.near(p)] if prose else up
        maybe = []
        if cwd and shell:   # $ROOT/../table, $(dirname $ROOT)/table: the start is most likely here, the project's root or its parent
            tops = [r for r in self.roots if self.inside(cwd, [r])]
            ms = re.findall(r"(?:\$\w+|[})`])[\"']?(/[^\s\"'`;|&<>()\\,]+)", t)
            found += [p for m in ms for b in [cwd, *tops, *map(os.path.dirname, tops)] if self.near(p := b + m)]
            # `cd $ROOT/.. && cat table/x`
            maybe = [p for m in ms for b in [cwd, *tops] if self.holds(p := os.path.normpath(b + m)) and not self.inside(p)]
        if p := next((p for p in found if self.outside(p)), None):
            return "path", p
        if shell:   # `cd ~/work && cat table/x`: from a parent of an allowed folder a relative path reaches its siblings
            at = [p for p in (os.path.normpath(x.rstrip("*")) for x in found + [cwd or "/"]) if p != "//" and self.holds(p) and not self.inside(p)]
            at += [HOME] if re.search(r"(?<![\w.~/-])(?:~|\$HOME|\$\{HOME\})/?(?![\w./-])",
                                         re.sub(r"\s=~|\$(?:\d+|NF)\s*!?~(?=\s*[/\"])", " ", t)) \
                or re.search(r"(?:^|[;&|(\n])[ \t]*cd[ \t]*(?:$|[;&|)\n])", s) else []
            if (at or maybe) and self.DEEP.search(t):
                return "path", (at + maybe)[0]
            words = {re.sub(r"^\$\w+/|^\$\{\w+\}/", "", w).rstrip("….:*]}") for w in re.findall(r"[^\s\"'`;|&<>()\\,=]+", t)
                     if "://" not in w and not re.match(r"~|\$HOME\b|\$\{HOME\}", w)} - {""} if at or maybe else ()
            if p := next((p for b in maybe for w in words if self.near(p := os.path.join(b, w))), None):
                return "path", p
            for b in at:   # grows: `cd ~ && cd work && cat table/x`
                for w, q in ((w, os.path.normpath(os.path.join(b, w))) for w in words):
                    # one never opened in Claude Code counts too, when the word is a path or names something there
                    if self.inside(q, self.others) or ("/" in w or os.path.exists(q)) and self.outside(q):
                        return "path", q
                    if q not in at and self.holds(q) and not self.inside(q):
                        at.append(q)
            globs = [re.sub(r"^\$\w+/|^\$\{\w+\}/", "", w) for w in re.findall(r"[^\s\"'`;|&<>()\\,=]*[*?\[][^\s\"'`;|&<>()\\,=]*", t)
                     if "://" not in w and w[0] not in "/~"] if at or maybe else ()
            if p := next((p for b in at + maybe for w in globs for p in self.matches(os.path.join(b, w)) if self.outside(p)), None):
                return "path", p
        mine = [enc(r)[len(enc(h)) + 1:] for r in self.roots for h in self.homes if r.startswith(h + "/")]
        for m in self.coded.findall(t):
            c = m.rstrip("…")
            if not (c.startswith("-") or c.startswith("Library") or any(c == e or c.startswith(e + "-") or e.startswith(c if m != c else c + "-") for e in mine)):
                return "path", m
        m = self.names.search(s) if self.names else None
        m = m or (self.slug.search(s) if self.slug else None)
        m = m or next((m for m in re.finditer(r"(?<![\w.-])([\w.-]+/[\w.-]*)…", s) if self.cut(m[1].lower())), None)   # clipped
        m = m or next((m for m in (self.owned.finditer(s) if self.owned else ())
                       if (n := re.sub(r"\.git$", "", m[1].rstrip(".")).lower()) and n not in self.repos
                       and not (s[m.end():m.end() + 1] in ("…", "$") and any(x.startswith(n) for x in self.repos))), None)
        return ("name", m[0]) if m else None

    def why(self, f, text):
        """Why transcript F, whose excerpt is TEXT, stays back and the match that says so; "" when it may go."""
        cwds = dict.fromkeys(c for o in rows(f, True) if isinstance(c := o.get("cwd"), str))
        if c := next(filter(self.outside, cwds), None):
            return "ran in another project", c
        for o, i in calls(f, True):
            cwd = o.get("cwd") if isinstance(o.get("cwd"), str) else "/"
            where = "\n".join(str(i[k]) for k in ("command", "path", "file_path", "notebook_path", "pattern", "glob") if i.get(k))
            if "pattern" in i:   # Grep and Glob go through every folder below
                where = "rg " + where
            if i.get("owner") and i.get("repo"):   # a GitHub tool's
                where += f"\n-R {i['owner']}/{i['repo']}"
            w = self.points(where, cwd, True)
            # an edited file's ../ links start from its own folder
            base = os.path.dirname(os.path.join(cwd, str(i.get("file_path") or i.get("notebook_path") or "x")))
            if w := w or next(filter(None, (self.points(s, base) for k, v in i.items() if k != "command" for s in strings(v))), None):
                return f"a tool call has another project's {w[0]}", w[1]
        if w := next(filter(None, (self.points(text, c, prose=True) for c in cwds or [None])), None):
            return f"the excerpt has another project's {w[0]}", w[1]
        m = next(filter(None, (rx.search(text) for rx in self.hold)), None)
        return ("the excerpt matches waste-hold", m[0]) if m else ("", "")


def load(p):
    try:
        return json.load(open(p))
    except FileNotFoundError:
        return {}


def save(p, v):
    with open(p + ".part", "w") as f:
        json.dump(v, f, indent=1)
    os.replace(p + ".part", p)


def runs(d):
    """DIR's runs, oldest first: (number, folder, run.json)."""
    ns = sorted(int(n) for n in (os.listdir(d) if os.path.isdir(d) else []) if n.isdigit())
    return [(n, p, load(os.path.join(p, "run.json"))) for n in ns for p in [os.path.join(d, str(n))]]


def batches(p):
    """The ids of run folder P's batches; [] before a send, or when its answer was lost."""
    f = os.path.join(p, "batches.tsv")
    return [l.split("\t")[0] for l in open(f) if l.strip()] if os.path.isfile(f) else []


def was_sent(p):
    return any(os.path.exists(os.path.join(p, x)) for x in ("batches.tsv", "sending"))


def next_due(until):
    """The same day a month on (the 1st after it when that month is shorter), local time."""
    t = dt.datetime.fromtimestamp(until)
    y, m = t.year + t.month // 12, t.month % 12 + 1
    try:
        return t.replace(year=y, month=m).timestamp()
    except ValueError:
        return t.replace(year=y, month=m + 1, day=1).timestamp()   # never December: it has 31 days


def build(p, since, until, guard):
    """waste-batch's build into P for the window, behind GUARD: (sessions, estimated $)."""
    held, counts = [], {}

    def hold(f, text):
        w, what = guard.why(f, text)
        if w:
            held.append((os.path.basename(f)[:-6], os.path.basename(os.path.dirname(f)), w, " ".join(what.split())))
        else:
            counts[os.path.basename(f)[:-6]] = count(f)
        return w
    retro.END, retro.PROJECT, wb.HOLD = until, lambda f: any(k(f) for k in guard.filters), hold
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        n, usd = wb.build(p, str((until - since) / 86400))
    print(out.getvalue().split("\n--- first excerpt")[0])   # an excerpt has no place in the schedule's log
    with open(os.path.join(p, "held.tsv"), "w", errors="replace") as f:   # a match may be cut inside an emoji
        f.writelines("\t".join(h) + "\n" for h in held)
    save(os.path.join(p, "counts.json"), counts)
    return n, usd, len(held)


def find_lost(d, p):
    """The batch a cut-off send may have made: adopts the one made just after P/sending with as many requests."""
    mark = os.path.join(p, "sending")
    t, *answered = open(mark).read().split() or [os.path.getmtime(mark)]   # empty: the power went as it was written
    t = float(t)
    n = sum(1 for _ in open(os.path.join(p, "requests.jsonl")))
    others = {b for _, q, _ in runs(d) for b in batches(q)}   # an earlier run's own
    alike = [b for b in json.loads(wb.api(f"{wb.API}?limit=1000")).get("data", [])
             if b["id"] not in others and sum((b.get("request_counts") or {}).values()) == n]
    new = [b for b in alike if t - 60 <= epoch(b["created_at"]) <= t + 900]
    # an overloaded API: an hour on, a batch it did make would be listed; one of this size within a day may be it, this clock being off
    early = time.time() < t + 3600
    if answered and not new and (early or not any(abs(epoch(b["created_at"]) - t) < 86400 for b in alike)):
        why = f"the send got a {answered[0]} and " + (f"no batch made then is listed yet: the next call after {iso(t + 3600)} looks again" if early else
                                                      "made no batch: the next call builds and sends again")
        save(os.path.join(d, "stopped.json"), {"at": time.time(), "why": why})
        if not early:
            os.remove(mark)
        sys.exit(why)
    if len(new) != 1:
        why = (f"a send was cut off at {iso(t)} and {len(new)} batches of {n} requests match its time: not sent again. Look in "
                 f"the Console's batches: none there, delete {p} and run again; one there, write its id, a tab, "
                 f"claude-sonnet-5-5, a tab and {n} as {p}/batches.tsv")
        save(os.path.join(d, "stopped.json"), {"at": time.time(), "why": why})
        sys.exit(why)
    f = os.path.join(p, "batches.tsv")
    with open(f + ".part", "w") as o:
        o.write(f"{new[0]['id']}\tclaude-sonnet-5-5\t{n}\t{new[0]['created_at']}\n")
    os.replace(f + ".part", f)
    print(f"picked up batch {new[0]['id']}, whose send was cut off")


def send(p):
    """Sends P's requests once: P/sending is on disk before the POST, so a cut-off call is never repeated blindly."""
    mark = os.path.join(p, "sending")
    with open(mark, "x") as f:
        f.write(str(time.time()))
        f.flush()
        os.fsync(f.fileno())
    try:
        wb.send(p)
    except SystemExit as e:
        if re.match(r"4\d\d from ", str(e)):   # refused outright: no batch was made
            os.remove(mark)
        elif m := re.match(r"5\d\d(?= from )", str(e)):   # an error answer, perhaps after a batch was made: find_lost settles it
            with open(mark, "a") as f:
                f.write(f" {m[0]}")
        raise


def pick_up(d, n, p, r, wait):
    """Waits for run N's results, then writes its report and closes it. False: not ready yet."""
    if not batches(p):
        find_lost(d, p)
    ids = batches(p)
    if os.path.exists(stop_f := os.path.join(d, "stopped.json")):
        os.remove(stop_f)
    end = time.time() + wait
    while True:
        if not all(os.path.isfile(os.path.join(p, f"results-{b}.jsonl")) for b in ids):
            wb.fetch(p)
        if all(os.path.isfile(os.path.join(p, f"results-{b}.jsonl")) for b in ids):
            break
        if time.time() >= end:
            age = (time.time() - epoch(r["until"])) / 86400
            print(f"run {n}: results not ready: the next call picks them up" if age < 29 else
                  f"run {n}: no results after {age:.0f} days (the API keeps them 29): delete {p} to send its window again")
            return False
        time.sleep(POLL)
    got = wb.answers(p)[0]
    if not got:
        save(os.path.join(p, "run.json"), {**r, "state": "failed"})
        why = f"run {n}: no session was classified (waste-batch.py report {p}): its window goes into the next run"
        save(stop_f, {"at": time.time(), "why": why, "settings": r.get("settings")})
        sys.exit(why)
    prev = next((x for x in reversed(runs(d)) if x[0] < n and x[2].get("state") == "done"), None)
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        wb.report(p)
    md = f"{d}-{n}.md"
    with open(md + ".part", "w") as f:
        f.write(out.getvalue() + "\n" + compare(p, r, prev))
    os.replace(md + ".part", md)
    retro.md2html(md, md[:-3] + ".html")
    save(os.path.join(p, "run.json"), {**r, "state": "done"})
    print(f"run {n}: report {md}")
    return True


def figures(p):
    """Run folder P's (sessions, requests, loops per PR and PRs, waste turns per 100 requests by type, waste share)."""
    got = wb.answers(p)[0]
    ix = {r["custom_id"]: r for r in retro.tsv(p, "sessions.tsv") if r["custom_id"] in got}
    reqs = sum(int(r["requests"]) for r in ix.values())
    n = collections.Counter()
    for sid, c in load(os.path.join(p, "counts.json")).items():
        n.update(c if sid in ix else {})
    turns = collections.Counter()
    for sid in ix:
        for x in got[sid].get("findings") or []:
            turns[x.get("type")] += x.get("turns") or 0
    usd = sum(float(r["usd"]) for r in ix.values())
    lost = sum(float(r["usd"]) * float(got[s].get("waste_share") or 0) for s, r in ix.items())
    per = lambda a, b, k=1: f"{k * a / b:.2f}" if b else "-"
    rows = [("sessions", str(len(ix))), ("requests", str(reqs)), ("PRs opened", str(n["prs"]))]
    rows += [(f"{k} per PR", per(n[k], n["prs"])) for k in ("rebases", "force-pushes", "CI watches")]
    rows += [(f"waste turns per 100 requests: {t}", per(turns[t], reqs, 100)) for t in TYPES]
    rows += [("waste turns per 100 requests: all", per(sum(turns.values()), reqs, 100)),
             ("waste share of cost", f"{lost / usd:.1%}" if usd else "-")]
    return rows


def compare(p, r, prev):
    span = lambda x: f"{x['since'][:10]} to {x['until'][:10]}"
    held = collections.Counter(l.rstrip("\n").split("\t")[2] for l in open(os.path.join(p, "held.tsv")))
    out = ["## Against the previous run", ""]
    if prev:
        old = dict(figures(prev[1]))
        out += [f"| | previous ({span(prev[2])}) | this run ({span(r)}) |", "|---|---|---|"]
        out += [f"| {k} | {old[k]} | {v} |" for k, v in figures(p)]
    else:
        out += [f"No previous run. This one: {span(r)}.", "", "| | this run |", "|---|---|"]
        out += [f"| {k} | {v} |" for k, v in figures(p)]
    out += ["", "Rebases, force-pushes, CI watches and PRs are counted in the transcripts; waste turns are the model's "
            "estimates. The runs may differ in projects, models and length.", "", "## Kept back", ""]
    out += [f"- {n} sessions: {w}" for w, n in held.most_common()] or ["No session of an allowed project."]
    out += ["- Sessions of projects outside `retro.waste.projects` are never read.", f"- List: `{p}/held.tsv`"]
    return "\n".join(out) + "\n"


def run(d, *opts):
    a, allow, cap = list(opts), [], 0.0
    while "--allow" in a:
        i = a.index("--allow")
        allow.append(a[i + 1])
        del a[i:i + 2]
    if "--cap" in a:
        i = a.index("--cap")
        cap = float(a[i + 1])
        del a[i:i + 2]
    if bad := [x for x in a if x not in ("--now", "--dry-run")]:
        sys.exit(f"unknown option {bad[0]}")
    dry, now = "--dry-run" in a, time.time()
    os.makedirs(d, exist_ok=True)
    lock = open(os.path.join(d, "lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("another waste run is at work")
    rs = runs(d)
    if not dry and (op := next((x for x in rs if x[2].get("state") not in ("done", "failed") and was_sent(x[1])), None)):
        return pick_up(d, *op, WAIT)
    last = next((x for x in reversed(rs) if x[2].get("state") == "done"), None)
    since = epoch(last[2]["until"]) if last else now - 30 * 86400
    if last and not dry and "--now" not in a and now < next_due(since):
        return print(f"not due: last run to {last[2]['until']}, next {iso(next_due(since))}")
    # Fail closed: without both, nothing is even built.
    if not allow or any(not x.startswith("/") for x in allow):
        sys.exit("nothing sent: no allowed projects (retro.waste.projects, a list of folders)")
    if not 0 < cap < float("inf"):
        sys.exit("nothing sent: no cap (retro.waste.cap, in dollars)")
    stop_f = os.path.join(d, "stopped.json")
    old, settings = load(stop_f), [cap, sorted(allow)]
    if not dry and "--now" not in a and old.get("settings") == settings and now < old["at"] + RETRY:
        return print(f"stopped {iso(old['at'])}: {old['why']}; tried again {iso(old['at'] + RETRY)}, with --now, or once the settings change")
    # One cut off before its send is built again under its own number.
    n = max([x[0] for x in rs if was_sent(x[1]) or x[2].get("state") == "done"], default=0) + 1
    p = os.path.join(d, "dry-run" if dry else str(n))
    if not dry:
        wb.api(f"{wb.API}?limit=1")   # no key, no network, a refused key: found out before the build and the send
    shutil.rmtree(p, ignore_errors=True)
    guard = Guard(allow)
    count_, usd, held = build(p, since, now, guard)
    if guard.plain:
        print(f"projects whose name is an ordinary word, caught by their path only (waste-hold can add the name): {', '.join(guard.plain)}")
    if guard.weak:
        print(f"first words of projects' names, not caught alone (waste-hold can add one that is a client's): {', '.join(guard.weak)}")
    if guard.spaced:
        print(f"projects whose name is ordinary words, not caught when written with a space (waste-hold can add it): {', '.join(guard.spaced)}")
    why = f"nothing sent: no session to send ({held} kept back, see {p}/held.tsv)" if not count_ else \
        f"nothing sent: the estimate ${usd:.2f} is over the cap ${cap:.2f} (retro.waste.cap)" if usd > cap else ""
    if dry:
        return print(f"\ndry run: {why or f'would send {count_} sessions, about ${usd:.2f} of the ${cap:.2f} cap'}; {held} kept back: {p}/held.tsv")
    if why:
        save(stop_f, {"at": now, "why": why, "settings": settings})
        sys.exit(why)
    r = {"since": iso(since), "until": iso(now), "settings": settings}
    save(os.path.join(p, "run.json"), r)
    send(p)
    pick_up(d, n, p, r, WAIT)


def status(d):
    rs = runs(d)
    last = next((x for x in reversed(rs) if x[2].get("state") == "done"), None)
    md = f"{d}-{last[0]}.md" if last else ""
    rep = f", report {md}" if os.path.isfile(md) else ""   # an adopted run has none
    print(f"  last run: {last[0]}, to {last[2]['until']}{rep} · next due {iso(next_due(epoch(last[2]['until'])))}" if last else
          "  last run: none · next due now, over the last 30 days")
    for n, p, r in rs:
        if r.get("state") not in ("done", "failed") and was_sent(p):
            print(f"  run {n}: " + ("sent, results not picked up yet" if batches(p) else
                                    "its send was cut off: the next call looks for its batch"))
    if s := load(os.path.join(d, "stopped.json")):
        print(f"  stopped {iso(s['at'])}: {s['why']}")
    for what, x in (("API key", os.path.join(CONFIG, "anthropic", "batch-api-key")), ("deny pattern", os.path.join(CONFIG, "scrub-deny")),
                    ("waste-hold", os.path.join(CONFIG, "waste-hold"))):
        print(f"  {what}: {x if os.path.isfile(x) else f'no {x}'}")


def adopt(d, old):
    old = os.path.abspath(old)
    if [x for x in runs(d) if was_sent(x[1]) or x[2].get("state") == "done"]:
        sys.exit(f"{d} has runs already: adopt is for the run before the first")
    ix = retro.tsv(old, "sessions.tsv")
    made = [l.rstrip("\n").split("\t")[3] for l in open(os.path.join(old, "batches.tsv"))]
    if not ix or not wb.answers(old)[0]:
        sys.exit(f"{old} has no fetched results")
    since, until = min(r["start"] for r in ix) + ":00Z", iso(epoch(min(made)))
    retro.END = epoch(until)
    retro.window((retro.END - epoch(since)) / 86400)
    paths = {os.path.basename(f)[:-6]: f for r in retro.roots() for f in glob.glob(f"{r}/*/*.jsonl")}
    counts = {r["custom_id"]: count(paths[r["custom_id"]]) for r in ix if r["custom_id"] in paths}
    p = os.path.join(d, "0")
    os.makedirs(p, exist_ok=True)
    for x in ["sessions.tsv", "batches.tsv", *(os.path.basename(q) for q in glob.glob(f"{old}/results-*.jsonl"))]:
        shutil.copy(os.path.join(old, x), p)
    save(os.path.join(p, "counts.json"), counts)
    save(os.path.join(p, "run.json"), {"since": since, "until": until, "state": "done"})
    print(f"last run: {since} to {until}, {len(ix)} sessions ({len(ix) - len(counts)} transcripts gone, not counted) · next due {iso(next_due(retro.END))}")


if __name__ == "__main__":
    cmds = {"run": run, "status": status, "adopt": adopt}
    if len(sys.argv) < 3 or sys.argv[1] not in cmds:
        sys.exit(__doc__)
    cmds[sys.argv[1]](os.path.abspath(sys.argv[2]), *sys.argv[3:])
