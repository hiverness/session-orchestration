# agy-deny.awk: does a shell command run one of agy-run's deny rules? For agy-gate.sh --host; the command on stdin,
#   awk -v rules='curl;git push;gh api -X POST' -f agy-deny.awk
# prints `ok`, or `deny WORDS` (the call that matched), or `lost` (it can't follow the text: the caller denies).
# It splits the text into the simple commands a shell would run, in one pass: quotes, comments, heredocs, redirections,
# ${…}, $(…) and `…`, case patterns, [[ … ]] and arrays; text a shell gets (sh -c, eval, watch, trap; echo, a heredoc or
# a <<< before a shell that reads its stdin) is read as commands too. A rule matches a command's first words, past
# wrappers (env, sudo, xargs, timeout, find -exec …), git's and gh's own flags between them, any case (macOS finds
# CURL), a path before the first.
# After `ok` come records, one a line, fields after a \037, for agy-reach.sh: what this command deletes and pushes, and
# where. D PATH… (deletes these), G WORD… (git's arguments), C DIR P FIRST (cd; `-`: back; P: with -P; FIRST: a plain cd in
# no if, loop or function), c DIR (may run there), A (&&), E OP (another operator or a line's end, `n`), ( and ) (a
# subshell), Q (text a shell gets: it may run in any folder seen; V: this shell, by eval). A `$` in a field: not readable.
# shortcut: a word the shell builds (a variable, $'\x63url', {curl,x}), an interpreter (python3 -c), a script file and
# the rest of features/gemini.md's list get past, as past agy's own prefix rules; read those if a role is ever seen
# doing it.
{ L[++nl] = $0 }
END {
  SQ = "\047"; BQ = "\140"; US = "\037"
  nr = split(rules, R, ";"); if (!nr) { print "lost"; exit }
  if (!lex(L, nl, 0)) { print "lost"; exit }
  # QT: text a shell reads, found on the way; MODE 1: a heredoc body, where only $(…) and `…` run
  for (qi = 1; qi <= qn; qi++) {
    if (qi > 500) { print "lost"; exit }
    split("", T); m = split(QT[qi], T, "\n"); rec(QE[qi] ? "V" : "Q")
    # (an unclosed quote in it is no command a shell runs, or prose in a heredoc)
    lex(T, m, QM[qi])
  }
  print (HIT != "" ? "deny " substr(HIT, 1, 200) : LOST ? "lost" : "ok")
  if (HIT == "" && !LOST) for (qi = 1; qi <= nrec; qi++) print REC[qi]
}
function rec(s) { REC[++nrec] = s }
function fld(w) { gsub(/[\n\r\037]/, "$", w); return US w }
# HOLD: what find -exec, xargs or parallel puts a path in the text for
function queue(t, mode,   p, s) {
  if (HOLD != "") { while (p = index(t, HOLD)) { s = s substr(t, 1, p - 1) "$"; t = substr(t, p + length(HOLD)) } t = s t }
  QT[++qn] = t; QM[qn] = mode; QE[qn] = EV
}
function add(s) { cur[lv] = cur[lv] s; has[lv] = 1 }
# endword: the word being read is done: a word of the command, a redirection's target (dropped) or a <<<'s text
function endword(   w) {
  if (!has[lv]) return
  w = cur[lv]; cur[lv] = ""; has[lv] = 0
  if (skip[lv] == 2 || w ~ /[ \t\n;&|]/) ALLT[++alln] = w
  if (skip[lv]) { skip[lv] = 0; return }
  W[lv, ++N[lv]] = w
  if (w == "]]") br[lv] = 0
  if (w == "[[" && first(N[lv])) br[lv] = 1
}
# first: word I of the command is where its name stands: only if, while, !, time and the like before it
function first(i) { while (--i > 0 && (W[lv, i] ~ KEY || W[lv, i] ~ /^(time|-p)$/)); return i <= 0 }
# pat: in a case's pattern, up to its `)`: no command
function endcmd() {
  endword()
  if (pat[lv]) { if (N[lv] && W[lv, 1] == "esac") pat[lv] = 0 }
  else if (N[lv] && kind[lv] != "a") check(lv)
  N[lv] = 0; skip[lv] = 0
}
# a level: K "(" a $(…) or <(…), "`" a `…`, "{" a ${…} (inq: in double quotes), "a" an array or a glob's (…)
function push(k) {
  if (k == "(" || k == BQ) rec("(")
  lv++; kind[lv] = k; N[lv] = 0; cur[lv] = ""; has[lv] = 0; skip[lv] = 0; dq[lv] = 0; depth[lv] = 0
  pat[lv] = 0; br[lv] = 0; ar[lv] = 0; inq[lv] = k == "{" && (dq[lv - 1] || inq[lv - 1])
}
function pop() { if (kind[lv] != "{") endcmd(); if (br[lv]) LOST = 1; if (kind[lv] == "(" || kind[lv] == BQ) rec(")"); lv--; add("$") }
function brace(s) { if (s ~ /^([ \t|]|$)/) LOST = 1; push("{"); return s }   # (${ cmd; }: bash 5.3 runs it)
# lex LINES M MODE: 0 when the text ends inside a quote, a ${…} or a $(…)
function lex(A, m, mode,   i, s, p, c, d, r, h, body, j, b, found, cont) {
  KEY = "^(then|do|else|elif|if|while|until|!|[{])$"
  lv = 0; push(""); hn = 0; SH = 0; RD = 0; alln = 0; dq[lv] = mode; sq = 0; cdep = 0
  for (i = 1; i <= m; i++) {
    s = A[i]; cont = 0
    while (1) {
      if (sq) {   # in quotes that hold no code: 1 a plain one, 2 a $-quoted one, where a backslash escapes
        p = match(s, sq == 1 ? "[" SQ "]" : "[" SQ "\\\\]")
        if (!p) { add(s "\n"); break }
        add(substr(s, 1, p - 1)); c = substr(s, p, 1); s = substr(s, p + 1)
        if (c == SQ) sq = 0
        else { d = substr(s, 1, 1); add(d == "n" || d == "r" ? "\n" : d == "t" ? "\t" : d); s = substr(s, 2) }
        continue
      }
      if (dq[lv]) {
        if (!match(s, "[\"\\\\$" BQ "]")) { add(s "\n"); break }
        p = RSTART; add(substr(s, 1, p - 1)); c = substr(s, p, 1); d = substr(s, p + 1, 1)
        if (c == "\\") {
          if (p == length(s)) break   # a line joined to the next
          if (d == BQ && inbq()) LOST = 1
          if (index("\"\\$" BQ, d)) add(d); else add(c d)
          s = substr(s, p + 2); if (s == "") { add("\n"); break }
        } else if (c == "$" && d == "(") { push("("); s = substr(s, p + 2); if (s ~ /^[(]/) ar[lv] = 1 }
        else if (c == "$" && d == "{") s = brace(substr(s, p + 2))
        else if (c == BQ) { s = substr(s, p + 1); tick() }
        else if (c == "\"" && !(mode && lv == 1)) { dq[lv] = 0; has[lv] = 1; s = substr(s, p + 1) }
        else { add(c); s = substr(s, p + 1) }
        continue
      }
      if (kind[lv] == "{") {
        if (!match(s, "[}\"\\\\$" SQ BQ "]")) { add(s "\n"); break }
        p = RSTART; add(substr(s, 1, p - 1)); c = substr(s, p, 1); d = substr(s, p + 1, 1); r = substr(s, p + 1); s = r
        if (c == "}") pop()
        else if (c == "\\") { if (r == "") break; add(d); s = substr(r, 2) }
        else if (c == "\"") dq[lv] = 1
        else if (c == SQ) {   # in double quotes: text in ${v:-it's}; in ${v#'x'} shells differ
          if (!inq[lv]) sq = 1; else if (cur[lv] ~ /^[A-Za-z0-9_@*!]+(\[[^]]*\])?:?[-=?+]/) add(c); else LOST = 1
        }
        else if (c == BQ) tick()
        else if (d == "(") { push("("); s = substr(r, 2); if (s ~ /^[(]/) ar[lv] = 1 }
        else if (d == "{") s = brace(substr(r, 2))
        else add(c)
        continue
      }
      if (!match(s, "[ \t\"\\\\$;&|()<>#" SQ BQ "]")) { if (s != "") add(s); endword(); if (!br[lv]) { endcmd(); rec("E" US "n") } break }
      p = RSTART; if (p > 1) add(substr(s, 1, p - 1))
      c = substr(s, p, 1); d = substr(s, p + 1, 1); r = substr(s, p + 1)
      if (c == "\\") { if (r == "") { cont = 1; break } if (d == BQ && inbq()) LOST = 1; add(d); s = substr(r, 2) }
      else if (c == " " || c == "\t") { endword(); s = r }
      else if (c == "#") {   # (a comment in `…` ends with it)
        if (has[lv]) { add(c); s = r } else s = kind[lv] == BQ && (p = index(r, BQ)) ? substr(r, p) : "" }
      else if (c == SQ) { sq = 1; has[lv] = 1; s = r }
      else if (c == "\"") { dq[lv] = 1; has[lv] = 1; s = r }
      else if (c == "$" && d == SQ) { sq = 2; has[lv] = 1; s = substr(r, 2) }
      else if (c == "$" && d == "\"") s = r
      else if (c == "$" && d == "(") { push("("); s = substr(r, 2); if (s ~ /^[(]/) ar[lv] = 1 }
      else if (c == "$" && d == "{") s = brace(substr(r, 2))
      else if (c == "$") { add(c); s = r }
      else if (c == BQ) { s = r; tick() }
      else if (br[lv]) { endword(); s = br[lv] ? r : substr(s, p) }   # an operator of [[ … ]], or what follows its ]]
      else if (c == "(") {
        s = r
        if (cur[lv] == "=") { push("("); continue }   # zsh's =(…) runs it
        if (has[lv] && (cur[lv] ~ /=$/ || (cur[lv] != "!" || !first(N[lv] + 1)) && cur[lv] ~ /[!?*+@]$/)) { push("a"); continue }
        endcmd(); if (pat[lv]) continue
        depth[lv]++; rec("("); if (d == "(") ar[lv] = 1
      }
      else if (c == ")") {
        endcmd(); s = r
        if (pat[lv]) pat[lv] = 0
        else if (depth[lv]) { rec(")"); if (!--depth[lv] && kind[lv] != "(") ar[lv] = 0 }
        else if (kind[lv] == "(" || kind[lv] == "a") pop()
      }
      else if (c == "<" || c == ">") {
        if (d == "(") { push("("); s = substr(r, 2); continue }
        if (cur[lv] ~ /^([0-9]+|[{][A-Za-z_0-9]+[}])$/) { cur[lv] = ""; has[lv] = 0 } else endword()
        if (c == "<" && substr(r, 1, 2) == "<<") { s = substr(r, 3); skip[lv] = 2; continue }
        if (c == "<" && d == "<") {
          s = substr(r, 2); hn++; HD[hn] = 0; if (sub(/^-/, "", s)) HD[hn] = 1
          HA[hn] = ar[lv]; sub(/^[ \t]+/, "", s); h = ""; HQ[hn] = 0
          while (match(s, "^([^ \t;&|<>()\"\\\\" SQ "]+|\"[^\"]*\"|" SQ "[^" SQ "]*" SQ "|\\\\.)")) {
            b = substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1)
            if (b ~ ("^[\"" SQ "]")) { HQ[hn] = 1; b = substr(b, 2, length(b) - 2) } else if (b ~ /^\\/) { HQ[hn] = 1; b = substr(b, 2) }
            h = h b
          }
          HW[hn] = h; continue
        }
        sub(/^[<>&|]+/, "", r); s = r; skip[lv] = 1 }
      else if (c == "&" && d == ">") { endword(); s = r }
      else {   # ; & |
        endcmd(); s = r
        if (c == "&" && d == "&") { s = substr(r, 2); rec("A") } else rec("E" US c)
        if (c == ";" && d ~ /[;&]/ && sub(/^[;&|]+/, "", s)) pat[lv] = 1
      }
    }
    # the bodies of the heredocs this command line opened: after its end, not a line inside it
    if (cont || sq || dq[lv] || kind[lv] == "{") continue
    for (j = 1; j <= hn; j++) {
      body = ""; found = 0
      while (i < m) {
        b = A[++i]; if (!HQ[j]) while (b ~ /\\$/ && i < m && odd(b)) b = substr(b, 1, length(b) - 1) A[++i]
        if (HD[j]) sub(/^\t+/, "", b)
        if (b == HW[j]) { found = 1; break }
        body = body b "\n"
      }
      # not a heredoc after all (<< in $((…))), or a shell reads it: commands
      if (!found || SH || HA[j]) queue(body, 0); else if (!HQ[j] && body ~ ("[$][({]|" BQ)) queue(body, 1)
      ALLT[++alln] = body
    }
    hn = 0
  }
  found = !sq && (mode ? lv == 1 : !dq[lv] && lv == 1) && !br[lv]
  while (lv > 1) pop()
  endcmd()
  return found
}
function odd(b,   k) { k = length(b); while (k && substr(b, k, 1) == "\\") k--; return (length(b) - k) % 2 }
function inbq(   k) { for (k = lv; k; k--) if (kind[k] == BQ) return 1; return 0 }
function tick() { if (kind[lv] == BQ && !dq[lv]) pop(); else push(BQ) }
function base(w) { sub(/.*\//, "", w); return tolower(w) }
function join(v, a, n,   t) { t = W[v, a]; while (++a <= n) t = t " " W[v, a]; return t }
# reads: a shell takes commands from its stdin: whatever text came before may be it, and any heredoc from here on
function reads(   t) { SH = 1; for (t = 1; t <= alln; t++) queue(ALLT[t], 0); alln = 0 }
# shell: `sh` is word J of the command: its -c text, a script file (its arguments and stdin are data), or its stdin
function shell(v, j, n, k,   w, code, in_) {
  for (j++; j <= n; j++) {
    w = W[v, j]
    if (w ~ /^--command=/) { queue(substr(w, 11), 0); return }
    if (w == "--command" || w ~ /^-[A-Za-z]*c[A-Za-z]*$/) code = 1
    else if (w ~ /^-[A-Za-z]*s[A-Za-z]*$/) in_ = 1
    if (w ~ /^[-+][A-Za-z]*[oO]$/ || w ~ /^--(rcfile|init-file)$/) j++
    else if (w !~ /^[-+]./) {
      if (code) { queue(w, 0); if (RD && w ~ /[$]/) reads(); return }
      if (w ~ /^\/dev\/(stdin|fd\/0)$/) break
      if (w != "-" && k != "su" && !in_) return
    }
  }
  reads()
}
# check V: the simple command W[V, 1..N[V]]
function check(v) { HOLD = FX ? "{}" : ""; EV = 0; check_(v); HOLD = ""; EV = 0 }
function check_(v,   n, j, w, k, prev, wrap, t, op, wraps, h) {
  n = N[v]
  # cdep: how many if, loop, case or { are open
  for (j = 1; j <= n && W[v, j] ~ KEY; j++) if (W[v, j] ~ /^(if|while|until|[{])$/) cdep++
  if (j <= n && W[v, j] ~ /^(for|select|case)$/) cdep++
  if (W[v, 1] ~ /^(fi|done|esac|[}])$/ && cdep) cdep--
  for (j = 1; j <= n; j++) if (W[v, j] ~ /^GIT_(DIR|WORK_TREE)=/) { t = W[v, j]; sub(/^[^=]*=/, "", t); rec("c" fld(t)) }
  for (j = 1; j <= n; j++) {
    w = W[v, j]; k = base(w); prev = j > 1 ? W[v, j - 1] : ""
    # a string the wrapper runs, whatever word it looks like (a plain one is read below)
    if (wrap ~ /^(env|script|flock|rtk)$/) {
      if (w ~ /^(-[iv0]*S|-c|--split-string=|--command=)./) { t = w; sub(/^(-[iv0]*S|-c|--[a-z-]+=)/, "", t); queue(t, 0) }
      else if (w ~ /[^A-Za-z0-9_.\/-]/ && (prev ~ /^(-[iv0]*S|--split-string|-[a-z]*c|--command)$/ || wrap == "rtk" && prev ~ /^(run|proxy|summary|err|test|--)$/)) queue(w, 0)
    }
    if (w ~ /^[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?[+]?=/) continue
    if (wrap ~ /^(env|sudo|doas|xargs)$/ && prev ~ /^-[uI]$/) continue   # a user, a name or a placeholder
    if (rule(v, j, n)) return
    reach(v, j, n, k, wraps " ")
    if (w ~ KEY) continue
    if (w == "function") { j++; continue }
    if (w == "case" && (wrap == "" || wrap == "time")) { if (W[v, j + 2] != "in" || j + 2 > n) LOST = 1; pat[v] = 1
      if (j + 3 <= n && W[v, j + 3] == "esac") { pat[v] = 0; if (kind[v] == "(") LOST = 1 }   # an empty case; in a $(…) a quoted "esac" is a pattern, whose `)` would end it
      return
    }
    if (k ~ /^(ba|z|da|k|a|c|tc|fi|rba|mk)?sh$/ || k == "su") { shell(v, j, n, k); if (k != "su") return }
    if (k == "read") RD = 1
    if (k == "eval") { if (W[v, j + 1] == "--") j++; if (j < n) { t = join(v, j + 1, n); EV = 1; queue(t, 0); if (RD && t ~ /[$]/) reads() } return }
    if (k == "trap") { if (W[v, j + 1] == "--") j++; if (j < n) queue(W[v, j + 1], 0); return }
    if (!op && k ~ /^(source|[.])$/) { if (W[v, j + 1] ~ /^(-|[$]|\/dev\/(stdin|fd\/0))$/ && j < n) reads(); return }
    if (k ~ /^(echo|print|printf)$/) {   # (kept for a shell that reads it: reads)
      for (j++; j <= n && W[v, j] ~ /^-[A-Za-z]+$/; j++);
      for (t = 0; t <= (k == "printf") && j + t <= n; t++) { w = join(v, j + t, n); gsub(/\\n/, "\n", w); gsub(/\\t/, " ", w); ALLT[++alln] = w }
      return
    }
    if (k ~ /^g?find$/) {
      roots(v, j, n); FD = 0
      for (t = j + 1; t <= n; t++) if (W[v, t] == "-delete") FD = 1
      if (FD) { t = "D"; for (w = 1; w <= nroot; w++) t = t fld(ROOT[w]); rec(t) }
      h = HOLD   # (a find in its -exec sets its own roots and HOLD)
      for (t = j + 1; t < n; t++) if (W[v, t] ~ /^-(exec|ok)(dir)?$/) { HOLD = h; roots(v, j, n); FX = 1; sub_check(v, t + 1, n); FX = 0 }
      return
    }
    if (k ~ /^fd(find)?$/) {   # what its -x or -X runs gets the paths it finds, as from xargs
      holders(v, j, n)
      for (t = j + 1; t <= n && W[v, t] != "--"; t++) {
        w = W[v, t]; if (!sub(/^(--exec(-batch)?(=|$)|-[HIusgiFalpLq01]*[xX])/, "", w)) continue
        if (w != "") W[v, t--] = w   # (-xrm, --exec=rm)
        W[v, t] = "xargs"; nroot = 0; FX = 1; sub_check(v, t, n); FX = 0
        while (t < n && W[v, t] != ";") t++   # (another -x may follow)
      }
      return
    }
    if (k == "command" && j < n && W[v, j + 1] ~ /^-[a-zA-Z]*[vV]/) return
    if (k ~ /^(g?time|coproc|env|command|builtin|rtk|sudo|doas|exec|nohup|nice|ionice|g?timeout|xargs|parallel|watch|caffeinate|setsid|g?stdbuf|arch|chroot|su|script|busybox|flock)$/) {
      wrap = k; wraps = wraps " " k; op = k ~ /^(g?timeout|chroot|script|flock)$/   # op: its first plain word is its own (a duration, a file)
      if (k == "watch") { for (t = j + 1; t <= n; t++) if (W[v, t] ~ /[ \t\n;&|]/) queue(W[v, t], 0) }
      if (k == "parallel") { for (t = j + 1; t <= n && W[v, t] != ":::"; t++) if (W[v, t] ~ /[ \t]/) queue(W[v, t] " $", 0) }
      if (k == "parallel") { HOLD = "{}"; holders(v, j, n) }
      if (k == "xargs") for (t = j + 1; t <= n; t++) if (W[v, t] ~ /^-[A-Za-z0-9]*[IJ]/) {
        HOLD = W[v, t]; sub(/^-[A-Za-z0-9]*[IJ]/, "", HOLD); if (HOLD == "") HOLD = W[v, t + 1]
        break
      }
      continue
    }
    if (wrap == "") return
    if (wrap == "rtk" && w ~ /^(proxy|run|summary|err|test)$/) continue
    # a wrapper's flags, a flag's value, a duration or count
    if (w ~ /^-/) continue
    if (w ~ /^[0-9.]+[smhd]?$/) { if (prev !~ /^-/) op = 0; continue }
    if (prev == "-arch" || prev ~ /^-[A-Za-z0-9]*[aguknpsCDUILPdEhotrRSefJ]$/ && !(wrap == "xargs" && prev ~ /[rtpo]$/) && !(wrap ~ /stdbuf$/ && prev ~ /^-[ioe]./) || prev ~ /^--(user|group|other-user|role|type|chroot|class|classdata|prompt|unset|chdir|split-string|signal|kill-after|max-args|max-procs|max-lines|max-chars|delimiter|arg-file|adjustment|host|interval|input|output|error|argv0|format)$/) continue
    if (op) { op = 0; continue }
    if (wrap == "coproc" && j < n && W[v, j + 1] == "{") continue
    return
  }
}
# held: a path that find -exec, fd, xargs or parallel puts in the word; holders: fd's and parallel's {//}, {.} … as {}
function held(w) { return HOLD != "" && index(w, HOLD) }
function holders(v, j, n) { while (++j <= n) gsub(/[{](\/\/|\/|[.]|\/[.])[}]/, "{}", W[v, j]) }
# roots: what find walks, as the paths of what is in it (-L follows links out of it: not readable)
function roots(v, j, n,   t, x, l) {
  nroot = 0
  for (t = j + 1; t <= n && W[v, t] ~ /^-([HLPEXdsx]+|O[0-9]*|f)$/; t++) if (W[v, t] ~ /L/) l = 1
  for (; t <= n && W[v, t] !~ /^[-(!]/; t++) { if (held(W[v, t])) l = 1; ROOT[++nroot] = W[v, t] "/*" }
  if (!nroot) ROOT[++nroot] = "./*"
  for (; t <= n; t++) if (W[v, t] == "-follow") l = 1
  if (l) ROOT[1] = "$"
}
# del: a deleted path as a field; find's {} is each thing in its roots
function del(w,   t, x, s) {
  if (!FX || !index(w, "{}")) return fld(w)
  for (t = 1; t <= nroot; t++) { x = ROOT[t]; s = s fld(w == "{}" ? x : "$") }
  return s
}
# reach: the record of a cd, a deletion or a git command, its name the word J
function reach(v, j, n, k, wraps,   t, w, x, s, dd, last, dir) {
  x = wraps ~ / (xargs|parallel) / ? US "$" : ""   # its other arguments come from stdin
  if (k !~ /^(cd|chdir|pushd|popd|git|g?(rm|rmdir|unlink|shred|truncate|mv)|srm|trash|rmtrash|rsync)$/) return
  if (wraps ~ / (env|sudo) /) for (t = 1; t < j; t++) {   # the folder it runs the command in
    w = W[v, t]
    if (w ~ /^(-[CD]|--chdir)$/) rec("c" fld(W[v, t + 1]))
    else if (sub(/^(-[CD]|--chdir=)/, "", w)) rec("c" fld(w))
  }
  if (k ~ /^(cd|chdir|pushd|popd)$/) {
    w = k ~ /^p/ ? "-" : "~"
    for (t = j + 1; t <= n; t++) if (W[v, t] !~ /^[-+]./) { w = W[v, t]; break } else if (W[v, t] ~ /^-[a-zA-Z]*P/) dir = 1
    rec("C" fld(w) US (dir ? "P" : "") US (j == 1 && !cdep ? "1" : "")); return
  }
  if (k == "git") {
    s = "G"
    for (t = j + 1; t <= n; t++) s = s fld(held(W[v, t]) ? "$" : W[v, t])
    rec(s x); return
  }
  s = "D" x; last = n
  if (k == "rsync") {
    for (t = j + 1; t <= n; t++) if (W[v, t] ~ /^--(del|remove-source)/) dd = 1
    if (!dd) return
    for (t = j + 1; t <= n; t++) if (W[v, t] !~ /^-/) s = s fld(W[v, t] ~ /:/ ? "/" W[v, t] : W[v, t] "/*")   # (a host: not here)
    rec(s); return
  }
  if (k ~ /mv$/) {   # it takes its sources away
    for (t = j + 1; t <= n; t++) if (W[v, t] ~ /^(-[A-Za-z]*t|--target-directory)/) dir = 1
    if (!dir) last = n - 1
  }
  for (t = j + 1; t <= last; t++) {
    w = W[v, t]
    if (!dd && w == "--") dd = 1
    else if (!dd && w ~ /^-./) { if (dir && w ~ /^(-[A-Za-z]*t|--target-directory)$/) t++ }
    else s = s del(w)
  }
  if (s != "D") rec(s)
}
# sub_check: the command find runs, as one of its own
function sub_check(v, a, n,   i, u) {
  u = "f" v; N[u] = 0
  for (i = a; i <= n && W[v, i] != ";" && W[v, i] != "+"; i++) W[u, ++N[u]] = W[v, i]
  if (N[u]) check(u)
}
# rule: a deny rule matches the words from J on
function rule(v, j, n,   i, q, P, x, at, w, f) {
  for (i = 1; i <= nr; i++) {
    x = split(tolower(R[i]), P, " ")
    if (base(W[v, j]) != P[1]) continue
    at = j + 1
    for (q = 2; q <= x; q++) {
      while (at <= n && (w = tolower(W[v, at])) != P[q] && W[v, at] ~ /^-/) {   # git's or gh's own flag, and its value
        at++; if (W[v, at - 1] ~ /^(-[CcRH]|--(git-dir|work-tree|namespace|exec-path|config-env|attr-source|repo|hostname|header))$/) at++
      }
      if (at > n || tolower(W[v, at]) != P[q]) break
      at++
    }
    if (q <= x) continue
    if (HIT == "") { f = ""; for (q = j; q < at; q++) f = f (f == "" ? "" : " ") W[v, q]; gsub(/[\n\t]/, " ", f); HIT = f }
    return 1
  }
  return 0
}
