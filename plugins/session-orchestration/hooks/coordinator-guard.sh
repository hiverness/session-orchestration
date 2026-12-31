#!/usr/bin/env bash
# PreToolUse in a coordinator session (context-watch.sh's cached kind; none cached yet: lib.sh classify
# on its first prompt and given name): three of SKILL.md's Rules as checks. In a task, chunk or review session: worker.md's
# rule that it starts no session (the last bullet).
# - Bash with a `cd` or `pushd` command word (at the start, or after `;`, `&`, `|`, `(` or a newline): refused (the
#   Bash tool keeps it, and `claude --bg` then starts outside the project). A quoted `; cd` is refused too. Two pass, each
#   alone in its call: `cd` to a handed command's folder while this session holds its live claim, and to the root.
# - Bash holding a relay block (`APPROVAL relayed from the user`) with `--resume`, `-r` or `--send-when-idle`: refused
#   (relaying.md: a relay is a SendMessage once the session is reachable; the worker's hook can't verify it otherwise).
# - Bash that is only this plugin's `session-status --relay KEY [ACTION]` by its full path: allowed, past the classifier.
#   So is a task, chunk, review or sub-coordinator's `session-status --handover --self -- 'NEXT STEP'` (its context mark).
# - Claude Code Desktop's start_session, hand_off_to_session or spawn_task (a sidebar session; spawn_task's on the user's
#   click on its chip): refused, in a subagent too, unless it is the start_session call
#   `--successor` prints (title NAME-next, its prompt running `--successor --started NAME`). A task goes to
#   `claude --bg`: a sidebar session is in no listing the status reads. Config start.sidebar true (a person key,
#   default false) lets all three through: the user chose sidebar tasks over the status's view of them.
#   Only the user turns it on: the person config files are guarded in every session (below).
# - Once its successor has started (swarm's handover/ID.over stamp): SendMessage, reply, the app's session starts and
#   any Bash but the handover's own steps (swarm coord, inbox, session prev-name) are refused; `swarm coord start` takes the project back.
# - Edit/Write/MultiEdit/NotebookEdit of a file inside the project root: allowed only in .claude/ (not its settings*.json
#   or hooks/), the replies folder, the handoff file (pending.file), the project memory (lib.sh memory_path: the file and its memory/ folder)
#   and the root's CLAUDE.md (once it exists) or CLAUDE.local.md while git doesn't track it (or the root is no git
#   repo: a worktree session can't reach it; a git error denies); never in
#   a task's worktree (.worktrees/, .claude/worktrees/). The path is resolved first (`..`, symlinks).
#   Outside the root (scratch, ~/.claude) is not the rule's business.
# - In a task, chunk or review session that answers to a coordinator (keyed, or messaged): start_session and
#   hand_off_to_session refused (worker.md: a task session starts no session), but a start_session that only shows the
#   user a card (initiation own_initiative or offer, no proposal_id), and spawn_task (a chip). start.sidebar doesn't change this. So is a Bash
#   `claude … --bg` (a start or a resume); `session-status --handover --self` runs its own, unseen here.
#   shortcut: only a cached kind is tested, so a session's first call isn't; upgrade if one starts sessions that early
# A sub-coordinator (cached kind `subcoordinator KEY`; uncached, a first line `Coordinate KEY`) gets the cd rule and
# limits of its own (subcoordinator.md): it starts only KEY's sessions with claude --bg (never a sidebar session, never
# a `Coordinate` prompt), messages (SendMessage, reply's `to`) and `claude stop`s no session whose name holds another
# key, and edits only <replies>/KEY.md, KEY-*.md and the project memory. Its open_pane is refused
# in register.tsx. A parent's start_session of a `Coordinate` prompt is refused even under start.sidebar.
# Every session and subagent: no tool call writes a pane grant (blocked.sh request, approved-action.sh; only the
# coordinator pane's Allow this call press or Yes click does): a Bash command naming both session-status and grants
# (unless it only reads or passes them as text, below), or a file tool's path into
# session-status/grants, is refused. So is a Bash command naming session-status/settings, or a file tool's path into it
# (a pane's settings override, which the turn.step hook applies to every request: a session that wrote it could raise
# its own model), the same for the session kind cache (session-status/handoff-ID.*, or a handoff-ID.kind name in any
# folder; context-watch.sh writes it: a session that wrote its own .kind could pass as a coordinator to --set,
# --handover and this guard) and for the
# plugin's store (plugins/store/session-orchestration_*.json: the paired phones and the phone page's pin). Each refuses
# a read too (resuming.md, Permission prompts and trust).
# A `claude` command with bypassPermissions, a skip-permissions flag or plan mode is refused in every session (the
# user runs those in their own terminal), and so is a task, chunk or review session's `session-status --set`.
# Any other session pays one bash start, a few string tests, and a jq read of a Bash call whose command names claude or
# session-status or holds a quote or a backslash (and, until context-watch caches its kind, lib.sh and a first-prompt
# read).
input=$(cat)
# deny REASON NAME: the decision, and NAME as a telemetry=full block line (lib.sh usage).
deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  ( l=$(cd "${0%/*}/.." 2>/dev/null && pwd)/lib.sh; cd "${cwd:-.}" 2>/dev/null; . "$l" && usage "coordinator-guard-$2" block "" "hooks/coordinator-guard.sh:${BASH_LINENO[0]}" ) >/dev/null 2>&1
  exit 0
}
# A text check on a Bash command reads simple commands: the command without quotes or backslashes (a backslash-newline
# first, so `cl''aude`, `c\laude` and `cla\<newline>ude` read as `claude`) split at `;`, `&`, `|`, `(`, `)`, a backtick
# and a newline. In each piece it drops the leading words `if then elif else do while until ! {`, NAME=value words and the
# wrapper words (env, nohup, command, exec, sudo, time, nice, timeout, xargs, setsid, stdbuf, caffeinate) with the
# options and numbers right after them; then an `eval` or an `sh|bash|zsh` with its options up to `-c` (`-lc` too), and
# repeats. The first word left, by its basename, is the command word. So `evals/` and `grep claude` are no command,
# and a flag of one command is not another's. Quoted text counts as words, so a quoted prompt holding `--set` or
# bypassPermissions can be refused: keeping a quoted string whole would hide `bash -c 'claude --bg …'` unless the -c
# body were parsed again, and a false refusal costs less (features/agent-settings.md).
# Pure bash, so no tool failure can fail open. The jq read runs only for a command naming claude or session-status, or
# holding a quote or a backslash (it might spell one of them split).
# shortcut: a text check. A command word built from a variable or a path, a script file, tmux or screen running it, a
# wrapper option that takes a value (`sudo -u USER claude`, `env -u X claude`, `exec -a N claude`), a split write path
# (`cd ~/.cache/session-status && echo > settings/x`) and an edit of Claude Code's files get past it; upgrade if one does
nc=   # the copy of a Bash command (the task rule below reads it too)
scmds() {
  local p w b i wr
  while IFS= read -r p; do
    read -ra w <<<"$p"
    while :; do
      i=0 wr=
      while [ "$i" -lt "${#w[@]}" ]; do
        b=${w[i]##*/}
        if [[ ${w[i]} =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then :
        elif [[ " if then elif else do while until ! { " == *" $b "* ]]; then :
        elif [[ " env nohup command exec sudo time nice timeout xargs setsid stdbuf caffeinate " == *" $b "* ]]; then wr=1
        elif [ -n "$wr" ] && [[ ${w[i]} == -* || ${w[i]} =~ ^[0-9]+$ ]]; then :
        else break; fi
        i=$((i + 1))
      done
      w=("${w[@]:i}"); b=${w[0]##*/}
      if [ "$b" = eval ]; then w=("${w[@]:1}")
      elif [[ $b == sh || $b == bash || $b == zsh ]]; then
        i=1; while [[ ${w[i]:-} == -* && ! ${w[i]} =~ ^-[a-z]*c[a-z]*$ ]]; do i=$((i + 1)); done
        [[ ${w[i]:-} =~ ^-[a-z]*c[a-z]*$ ]] || break
        w=("${w[@]:i+1}")
      else break; fi
    done
    [ "${#w[@]}" -eq 0 ] || echo "${w[*]}"
  done < <(tr ';&|()`' '\n\n\n\n\n\n' <<<"$nc")
}
q="'"; cmdre='"command": *"([^"\\]|\\.)*(claude|session-status|swarm|'$q'|\\\\|\\")'
if [[ $input =~ \"tool_name\":\ *\"Bash\" && $input =~ $cmdre ]]; then
  gc=$(jq -r '.tool_input.command // ""' <<<"$input") n=
  bs='\'; n=${gc//"$bs"$'\n'/}; n=${n//\'/}; n=${n//\"/}; n=${n//"$bs"/}; nc=$n
  fw='[^[:alnum:]_-]'
  # Claude Code's own flags stay with the user: a `claude` command with bypassPermissions, a --(allow-)dangerously-skip-permissions
  # token or --permission-mode plan
  pp="(^|$fw)--permission-mode([[:space:]]+|=)plan($fw|\$)" sp="(^|$fw)--(dangerously-skip-permissions|allow-dangerously-skip-permissions)($fw|\$)"
  while IFS= read -r p; do
    read -ra w <<<"$p"; [ "${w[0]##*/}" = claude ] || continue
    [[ $p == *bypassPermissions* || $p =~ $pp || $p =~ $sp ]] &&
      deny "Only the user starts claude with bypassPermissions, a skip-permissions flag or plan mode: they run it in their own terminal. Start it without them, or queue an ask." claude-mode
  done < <(scmds)
fi
# Every session, a subagent too: the person config files (a project's .claude/coordination.local.json, the person-wide
# ${XDG_CONFIG_HOME:-~/.config}/session-orchestration/config.json) hold the approvals (approvals.*, feedback.send,
# start.sidebar, start.handover), so a session that wrote them could grant itself one. An Edit/Write of either, or a Bash command that
# writes one, asks the user in an attended session and is refused in a background one. A write is a redirection to it,
# or a command word (at the start or after ; & | ( ) tee, rm, truncate naming it, sed -i (-i.bak, -Ei, --in-place) with it
# as a file operand (not in the script: a docs edit may name it), a sed script's `w` naming it, or
# mv, cp, ln, install with it last (the target: a copy from it is a read). So is setup's `--delegate`, `--no-delegate` or `--trust`,
# and `--migrate --apply=m1|m13` or `--decline=m13` (session-init writes approvals.delegate and .trusted without naming
# the file; declining m13 settles delegation on), within that command's own segment (to a ; & |, so a later echo label
# naming the flag isn't one). session-status's other writers (--purpose, --parent, --pane-section) don't
# touch approvals.
# shortcut: an interpreter or script that writes it without naming it, or a write after `cd ~/.config/session-orchestration`, isn't seen, nor a setup flag passed via xargs or a variable; upgrade if a session does that
# sedi_target: the person config file a sed in $c0 writes, read from its words (xargs lexes the quotes): with -i or -I
# (alone, joined as -i.bak, or in a cluster as -Ei) a file operand, never the script (the first operand when no -e/-f
# appears anywhere, GNU taking options after operands, or an -e/-f value, joined as -es/…/ or the next word); with or
# without -i a script's `w FILE` or `wFILE`. A segment runs to an unescaped ; & | (a `\;` is sed's operand). A piece
# xargs can't lex (an unclosed quote, as a `;` inside the script splits it) counts any mention from it to the
# command's end.
sedi_target() {
  local seg o t n i e x cl v nl=$'\n'
  local -a k ops sc
  while IFS= read -r seg; do
    if ! o=$(xargs printf '%s\n' <<<"${seg#*sed}" 2>/dev/null); then
      x=$(grep -oE "[^[:space:]\"'>]*$f" <<<"$seg${c0#*"$seg"}" | head -1); [ -z "$x" ] || { echo "$x"; return; }; continue
    fi
    k=(); while IFS= read -r t; do k+=("$t"); done <<<"$o"
    n=0 i= e= ops=() sc=()
    while [ "$n" -lt "${#k[@]}" ]; do
      t=${k[n]}
      case $t in
        --in-place*) i=1 ;;
        --expression=*) e=1 sc+=("${t#*=}") ;;
        --file=*) e=1 ;;
        --expression|--file) e=1 n=$((n + 1)); [ "$t" = --file ] || sc+=("${k[n]-}") ;;
        --line-length) n=$((n + 1)) ;;
        -[!-]*)   # a flag cluster, read letter by letter: i/I (in place) take the rest as a suffix, e/f the rest as their value
          cl=${t#-}
          while [ -n "$cl" ]; do
            case ${cl:0:1} in
              i|I) i=1; [[ ${#cl} = 1 && -z ${k[n+1]-x} ]] && n=$((n + 1)); break ;;   # BSD's `-i ''`
              e|f|l) if [ "${#cl}" -gt 1 ]; then v=${cl:1}; else n=$((n + 1)); v=${k[n]-}; fi   # GNU's -l N: a value, not the script
                [ "${cl:0:1}" = l ] || e=1; [ "${cl:0:1}" != e ] || sc+=("$v"); break ;;
            esac
            cl=${cl:1}
          done ;;
        -*) ;;
        *) ops+=("$t") ;;
      esac
      n=$((n + 1))
    done
    [ -n "$e" ] || [ "${#ops[@]}" = 0 ] || { sc+=("${ops[0]}"); ops=("${ops[@]:1}"); }
    for t in ${sc[@]+"${sc[@]}"}; do
      # `wFILE` runs to the line's end, so a URL's /www… in replacement text isn't one
      [[ $t =~ (^|[^[:alpha:]])[wW]([[:space:]]+[^[:space:]]*$f|[^[:space:]]*$f[[:space:]]*($|$nl)) ]] &&
        { x=${BASH_REMATCH[2]}; x=${x#"${x%%[![:space:]]*}"}; echo "${x%%[[:space:]]*}"; return; }
    done
    [ -n "$i" ] || continue
    for t in ${ops[@]+"${ops[@]}"}; do [[ $t =~ (^|/)$f$ ]] && { echo "$t"; return; }; done
  done < <(grep -oE "$w(sudo[[:space:]]+)?sed[[:space:]]"'([^;&|\]|\\.)*' <<<"$c0")
}
if [[ $input == *coordination.local.json* || $input == *session-orchestration/config.json* || $input == *--delegate* || $input == *--no-delegate* || $input == *--trust* || $input == *--apply=m1* || $input == *--decline=m1* ]]; then
  { read -r t0; read -r cwd; read -r p0; } < <(jq -r '.tool_name // "", .cwd // "", (.tool_input.file_path // .tool_input.notebook_path // "")' <<<"$input")
  f='(coordination\.local|session-orchestration/config)\.json'
  w='(^|[;&|(])[[:space:]]*(sudo[[:space:]]+)?'
  hit=
  case $t0 in
    Edit|MultiEdit|Write|NotebookEdit) [[ $p0 =~ (^|/)$f$ ]] && hit=$p0 ;;
    Bash) c0=$(jq -r '.tool_input.command // ""' <<<"$input") c0=$c0$'\n'${c0//$'\\\n'/ }   # as written and with continuations joined (a `\\` then a newline isn't one)
      hit=$(grep -oE ">[>|]?[[:space:]]*[\"']?[^[:space:];&|\"']*$f|$w(tee|rm|truncate)[[:space:]][^;&|]*$f|$w(mv|cp|ln|install)[[:space:]][^;&|]*$f[\"']?[[:space:]]*(\$|[;&|)])" <<<"$c0" | grep -oE "[^[:space:]\"'>]*$f" | head -1)
      [ -n "$hit" ] || hit=$(sedi_target)
      # segments end at a ; & | outside quotes, not one in a quoted value or a redirection (2>&1, &>); each line is
      # read twice, as written and without its quotes and backslashes (swarm 'init')
      [ -n "$hit" ] || ! grep -qE "(session-(status|init)|swarm[[:space:]]([^;&|]*[[:space:]])?(--|\\$)?init)[[:space:]][^;&|]*(--(no-)?(delegate|trust)|--apply=m1(3)?([^0-9]|\$)|--decline=m13([^0-9]|\$))" <<<"$(perl -pe 's/(\x27[^\x27]*\x27|"(?:[^"\\]|\\.)*")/(my $q = $1) =~ tr|;&\||   |; $q/ge; s/[0-9]*>&[0-9-]*|&>|>&/ /g; print; tr/\x27"\\//d' <<<"$c0")" || hit="setup's --delegate/--no-delegate/--trust, --apply=m1|m13 or --decline=m13 (.claude/coordination.local.json)" ;;
  esac
  if [ -n "$hit" ]; then
    r="Person config: ${hit/#"$HOME"/\~} holds the user's own settings, approvals among them (approvals.*, feedback.send, start.sidebar, start.handover), so only the user changes it; a session never does, or it could grant itself an approval. Don't route the change another way: give the user the exact change and why (in your report, or hand_command with the command), and go on without it."
    if [ "${CLAUDE_CODE_SESSION_ATTENDED:-}" = 1 ]; then
      jq -nc --arg r "$r" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
      exit 0
    fi
    deny "$r" person-config
  fi
fi
# grant_text_only: whether a Bash command naming both session-status and grants only reads them or passes them as
# text (a launch brief, a commit message, a feedback add): no command substitution outside single quotes; with quoted
# strings and escapes turned into a placeholder ($Q: no command, no redirection target), no redirection into a path
# naming grants or a variable, and every command a reader or messenger (a cd only beside plain readers), never an
# assignment first. Anything else is refused (fail closed: a list of writers leaks, `{ cp …; }`, `| xargs touch`,
# `curl -o`, `tar -C` …).
grant_text_only() {
  local s t r w a b o wr= cdw= nr= fd='^&[[:space:]]*([0-9]+-?|-)$' gitro='^(commit|log|status|diff|grep)$' ghro='^(pr|issue|search)$' sub='\$\(|`|[<>]\('
  # an escape and a $'…' string are lexed too, so `\'` never opens a string that hides a redirection or a command
  # (an escaped newline included: `.` stops at one, so a line continuation in "…" would shift the pairing)
  local c d u x qre='(?<e>\\[\s\S]|\$\$|\$'\''(\\[\s\S]|[^'\''\\])*'\'')|(?<s>'\''[^'\'']*'\'')|(?<d>"(\\[\s\S]|[^"\\])*")' esc='\\['\''"]|\$'\'''
  # flags that run a program, ended by anything that can't continue a flag name: rg's, and those of ugrep, which the
  # Bash tool runs as grep (no abbreviations in either); and a flag the shell assembles (`--p$z"re"`, `--pr?`: an
  # expansion or glob before its `=`, quoted text left out so `-g'*.json'` passes)
  # shortcut: a flag assembled from a quoted expansion beside other text (`--p"$z"r'e'`) isn't seen; grant_backed holds
  local rgx='--(pre|hostname-bin)([^a-z-]|$)' grx='--(filter|pager|view|config|save-config)([^a-z-]|$)|---'
  local rgsh='[[:space:]]-[^[:space:]=]*[]$*?[]'
  c=$(jq -r '.tool_input.command // ""' <<<"$input") || return 1
  # a substitution beside an escaped quote or a $'…' string: qre may pair the wrong quotes, so refused outright
  [[ $c =~ $sub && $c =~ $esc ]] && return 1
  # a substitution runs inside double quotes too: test with only single-quoted strings taken out
  s=$(jq -r --arg r "$qre" '.tool_input.command // "" | gsub($r; .d // "")' <<<"$input") || return 1
  [[ $s =~ $sub ]] && return 1
  s=$(jq -r --arg r "$qre" '.tool_input.command // "" | gsub($r; "$Q")' <<<"$input") || return 1
  # git's --output writes a file, grep's -O (--open-files-in-pager, any prefix down to --op, after bundled flags or a
  # number) runs a command: looked for in the whole command with quote marks dropped, so a quoted option
  # (`'--output=…'`, `$'--output=…'`, `-"O"`) shows too. Fails closed: a commit message holding ` -O` is refused too.
  local gitw='[[:space:]]\$*(--out|--op|-[A-Za-z0-9]*O)'
  d=${c//\$\'/\'}; d=${d//[\'\"\\]/}; u=${s//\$Q/}
  while IFS= read -r r; do
    r=${r##*>}
    # `>&1`, `>&-` copy or close a descriptor; `>&word`, `>& word` and `>|word` write the file word
    [[ $r =~ $fd ]] && continue
    # zsh's `>!`, `>>!`, `&>!`, `>&!` clobber the file like `>|`
    r=${r#&}; r=${r#[|!]}; r=${r#"${r%%[![:space:]]*}"}
    [[ $r == /dev/null ]] && continue
    [[ $r == *grants* || $r == *'$'* || -z $r ]] && return 1
    wr=1
  done < <(grep -oE '[0-9&]*>>?&?[|!]?[[:space:]]*[^[:space:];&|<>()]*' <<<"$s")
  t=$(sed -E 's/[0-9&]*>>?&?[|!]?[[:space:]]*[^[:space:];&|<>()]*//g' <<<"$s" | tr ';&|(){}' '\n\n\n\n\n\n\n')
  while read -r w a b; do
    # `Z=/cat touch …` runs touch: an assignment is never read as the command word
    [[ $w == *=* ]] && return 1
    case ${w##*/} in
      ''|ls|cat|head|tail|jq|wc|stat|echo|printf|true|test|'['|cut|tr) ;;
      # uniq writes a second operand; sort -o writes a file, -T makes temp files, --compress-program runs one. So only
      # listed flags, and operands with no glob, quoted word ($Q) or `-`; uniq takes one operand (fails closed on -f N)
      uniq|sort) o=0; read -ra x <<<"$a $b"
        for r in "${x[@]}"; do
          if [[ $w == *uniq && $r =~ ^-[cdiu]+$ || $w == *sort && $r =~ ^-([bdfgiMnrRuV]+|[kt][^\$]+)$ ]]; then :
          elif [[ $r == -* || $r == *[]\$*?[]* ]]; then return 1
          else ((++o)); fi
        done
        [[ $w == *sort ]] || ((o < 2)) || return 1 ;;
      # rg's --pre runs a program on each file searched, --hostname-bin one for the hostname; ugrep's --filter,
      # --pager and --view run one, --config loads options from a file and --save-config writes one
      rg|grep) x=$rgx; [[ ${w##*/} == grep ]] && x=$grx
        [[ ! $d =~ $x && ! $u =~ $x && ! " $u" =~ $rgsh ]] || return 1 ;;
      claude|session-status|feedback) nr=1 ;;
      swarm) [[ $w == */orchestrating-sessions/swarm ]] || return 1; nr=1 ;;
      cd) cdw=1 ;;
      git) [[ $a =~ $gitro && ! " $d" =~ $gitw ]] || return 1; nr=1 ;;
      gh) [[ $a =~ $ghro ]] || return 1; nr=1 ;;
      *) return 1 ;;
    esac
  done <<<"$t"
  # a cd only beside plain readers: after a cd into the grants folder, `> x` (or a glob target) writes a grant, and a
  # session started there (claude) or a git or gh run there writes by a relative name the guard never sees
  [[ -z $cdw || -z $wr$nr ]]
}
# shortcut: text only, so code that builds the path evades it; resuming.md "Permission prompts and trust" says why
# that is accepted
if [[ $input =~ \"tool_name\":\ *\"Bash\" && $input =~ session-status && $input =~ grants ]] &&
     jq -e '.tool_input.command // "" | test("session-status") and test("grants")' <<<"$input" >/dev/null 2>&1 &&
     ! grant_text_only ||
   [[ $input =~ \"(file_path|notebook_path)\":\ *\"[^\"]*session-status/grants ]]; then
  deny "A pane grant (~/.cache/session-status/grants) is written only by the coordinator pane's Allow this call press or Yes click, never by a tool call." pane-grant
fi
# the settings override (~/.cache/session-status/settings/ID.json) and the plugin's store: the same shape
if [[ $input =~ \"tool_name\":\ *\"Bash\" && $input =~ session-status/settings ]] &&
     jq -e '.tool_input.command // "" | test("session-status/settings")' <<<"$input" >/dev/null 2>&1 ||
   [[ $input =~ \"(file_path|notebook_path)\":\ *\"[^\"]*session-status/settings ]]; then
  deny "A pane's settings override (~/.cache/session-status/settings/ID.json) is written only by swarm session set, which a coordinator runs; a tool call that writes it would change a session's model or effort around that check." session-settings
fi
# the session kind cache (~/.cache/session-status/handoff-ID.kind and its stamps): the same shape, plus a
# handoff-….kind file name wherever its folder is (or isn't) named, so a `cd` into the cache first doesn't get past it
kre='session-status/handoff-|handoff-[^[:space:]/]*\.kind'
if [[ $input =~ \"tool_name\":\ *\"Bash\" && $input =~ $kre ]] &&
     jq -e '.tool_input.command // "" | test("session-status/handoff-|handoff-[^\\s/]*\\.kind")' <<<"$input" >/dev/null 2>&1 ||
   [[ $input =~ \"(file_path|notebook_path)\":\ *\"[^\"]*(session-status/handoff-|handoff-[^\"/]*\.kind) ]]; then
  deny "The session kind cache (~/.cache/session-status/handoff-ID.*) is written only by the plugin's hooks; a tool call that writes it would change what swarm session set and handover and this guard take the session for." session-kind
fi
if [[ $input =~ \"tool_name\":\ *\"Bash\" && $input =~ plugins/store && $input =~ session-orchestration ]] &&
     jq -e '.tool_input.command // "" | test("plugins/store") and test("session-orchestration")' <<<"$input" >/dev/null 2>&1 ||
   [[ $input =~ \"(file_path|notebook_path)\":\ *\"[^\"]*plugins/store/session-orchestration ]]; then
  deny "The plugin's store (~/.claude/plugins/store/session-orchestration_*.json) holds the paired phones and the phone page's pin; only the plugin's own module writes it, never a tool call." plugin-store
fi
# a subagent: its cd and edits aren't the coordinator's, but a sidebar session it starts is just as unseen; a
# sub-coordinator's subagent keeps the sub's limits (its starts and edits), all but the cd rule
sa=; [[ $input =~ \"agent_id\":\ *\"[^\"]+\" ]] && ! [[ $input =~ \"tool_name\":\ *\"mcp__ccd_session__(start_session|hand_off_to_session|spawn_task)\" ]] && sa=1
[[ $input =~ \"session_id\":\ *\"([A-Za-z0-9_-]+)\" ]] || exit 0
k=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handoff-${BASH_REMATCH[1]}.kind
over=${XDG_CACHE_HOME:-$HOME/.cache}/session-status/handover/${BASH_REMATCH[1]}.over
kind= skey=
if [ -f "$k" ]; then read -r kind skey _ < "$k"
# a subagent's transcript_path is its own: only a cached kind counts for it
elif [ -n "$sa" ]; then exit 0
# not cached yet (a first prompt or a resume classifies in a detached job): classify it here
elif [[ $input =~ \"transcript_path\":\ *\"([^\"]+)\" ]] && [ -f "${BASH_REMATCH[1]}" ]; then
  tp=${BASH_REMATCH[1]} c=.; [[ ! $input =~ \"cwd\":\ *\"([^\"]+)\" ]] || c=${BASH_REMATCH[1]}
  read -r kind skey < <( cd "$c" 2>/dev/null; . "${0%/*}/../lib.sh" && f=$(first_prompt "$tp" 50) && { [ -n "$f" ] || [ -z "$(sed -n '51{p;q;}' "$tp")" ] || f=$(first_prompt "$tp"); } &&
    { classify "$f" "$tp" "$(adapter_path . 2>/dev/null)"; [[ $kind == *coordinator ]] && echo "$kind $key"; } 2>/dev/null )
fi
# A task, chunk or review session starts no session (worker.md), under start.sidebar too: only its start calls go on.
# A sub-coordinator (KEY-coordinator, first line `Coordinate KEY`): the coordinator's rules, and its own limits below.
task=
case $kind in coordinator) [ -z "$sa" ] || exit 0; skey= ;;
  subcoordinator) [ -n "$skey" ] && [ "$skey" != - ] || exit 0 ;;
  task|chunk|review) task=1 skey=; [[ $input =~ \"tool_name\":\ *\"(mcp__ccd_session__(start_session|hand_off_to_session)|Bash)\" ]] || exit 0
    # its Bash rules below (--set, claude --bg, the self-handover) each need a command cmdre matches: skip the jq read
    [[ $input =~ \"tool_name\":\ *\"Bash\" && ! $input =~ $cmdre ]] && exit 0 ;;
  *) exit 0 ;;
esac

# one jq, NUL-separated (a command spans lines); the command last, so a NUL inside it cuts only itself
{ IFS= read -r -d '' tool; IFS= read -r -d '' cwd; IFS= read -r -d '' path; IFS= read -r -d '' cmd; } < <(jq -j '.tool_name // "",
  "\u0000", .cwd // "", "\u0000", (.tool_input.file_path // .tool_input.notebook_path // ""), "\u0000", .tool_input.command // "", "\u0000"' <<<"$input")
# Its successor has started (swarm's .over stamp): two coordinators acting on the same events do each thing twice.
# shortcut: a command naming a handover step passes whole, its chain included; read it by piece (scmds) if one is misused
if [ "$kind" = coordinator ] && [ -f "$over" ]; then
  re='(swarm|session-status)["'\'']? +(coord|inbox|session prev-name|--await|--inbox|--prev-name|--successor|--start)'
  case $tool in SendMessage|mcp__session-orchestration__reply|mcp__ccd_session__*) ;; Bash) [[ ! $cmd =~ $re ]] ;; *) false ;; esac &&
    deny "Your successor has started and runs this project now: do nothing yourself. Forward what reached you, its text on stdin, with \`swarm inbox add --from '<name> (<id8>)'\`, and end your turn. Only if the user says the successor is gone: \`swarm coord start\` takes the project back, once that session is closed." handed-over
fi
# The self-handover at the context mark (context-watch.sh prints it to a task, chunk or sub-coordinator): this plugin's
# session-status by its full path, --handover --self -- 'NEXT STEP', one line, no chain or substitution. Past the
# classifier, which reads it as a session start and refuses it in auto mode.
# shortcut: a path given quoted, with ~ or through a symlink isn't matched; it falls through to the classifier
if [ "$tool" = Bash ] && [ -z "$sa" ] && [ "$kind" != coordinator ] && ss=$(cd "${0%/*}/../skills/orchestrating-sessions" 2>/dev/null && pwd); then
  q=$'\'[^\'\n]+\'|"[^"$`\\\n]+"'
  re="[[:blank:]]+--self[[:blank:]]+--[[:blank:]]+($q)[[:blank:]]*\$"
  r=${cmd#"${cmd%%[![:blank:]]*}"}
  [[ $r == "$ss/session-status "* && ${r#"$ss/session-status"} =~ ^[[:blank:]]+--handover$re ||
     $r == "$ss/swarm "* && ${r#"$ss/swarm"} =~ ^[[:blank:]]+session[[:blank:]]+handover$re ]] &&
    jq -nc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", permissionDecisionReason: "the self-handover at the context mark (swarm session handover --self)"}}' && exit 0
fi
# starts CMD: each `claude … --bg` command word in CMD as NAME\x1fRESUME\x1fPROMPT\x1e; `!` for one the guard can't
# read (an unclosed quote, or one inside sh -c / eval). Its -n NAME, its --resume ID, its prompt (the last plain
# argument, past redirections and option values). Wrapper words (env, nohup, …) are looked through.
starts() {
  python3 -I -c '
import shlex, sys
P = ";&|()\n<>"
W = {"env", "nohup", "command", "exec", "time", "nice", "caffeinate", "sudo"}
V = {"--model", "--effort", "--permission-mode", "--add-dir", "--agent", "--agents", "--settings", "--mcp-config",
     "--append-system-prompt", "--system-prompt", "--fallback-model", "--allowedTools", "--allowed-tools",
     "--disallowedTools", "--disallowed-tools", "--session-id", "--output-format", "--input-format", "--max-turns"}
try:
    lx = shlex.shlex(sys.argv[1].replace("\\\n", " "), posix=True, punctuation_chars=P); lx.whitespace = " \t\r"; lx.whitespace_split = True; toks = list(lx)
except ValueError: print("!"); sys.exit()
seg = []; skip = False
for t in toks + [";"]:
    if skip: skip = False; continue
    if t and all(c in P for c in t) and ("<" in t or ">" in t):  # a redirection: drop its fd and its target
        if seg and seg[-1].isdigit(): seg.pop()
        skip = True; continue
    if t and all(c in P for c in t):
        s = seg; seg = []
        w = False
        while s and (("=" in s[0] and not s[0].startswith("-")) or s[0].rsplit("/", 1)[-1] in W or (w and (s[0].startswith("-") or s[0].isdigit()))):
            w = w or s[0].rsplit("/", 1)[-1] in W; s = s[1:]
        if not s: continue
        if s[0].rsplit("/", 1)[-1] in ("sh", "bash", "zsh", "eval") and any("claude" in a and "--bg" in a for a in s): print("!"); sys.exit()
        if s[0].rsplit("/", 1)[-1] != "claude" or "--bg" not in s: continue
        name = res = ""; pos = []; i = 1
        while i < len(s):
            a = s[i]; v = s[i + 1] if i + 1 < len(s) else ""
            if a in ("-n", "--name"): name = v; i += 1
            elif a.startswith("--name="): name = a[7:]
            elif a in ("-r", "--resume"): res = v; i += 1
            elif a in V: i += 1
            elif not a.startswith("-"): pos.append(a)
            i += 1
        sys.stdout.write(name + "\x1f" + res + "\x1f" + (pos[-1] if pos else "") + "\x1e")
    else: seg.append(t)
' "$1" || echo '!'
}
# other_key NAME: a task key NAME names that isn't the sub's own ($skey); fails when there's none. Its own sessions
# ($skey, $skey-…) and the parent (the root's coordinator) first: a session-name key pattern matches them whole.
other_key() {
  cd "${cwd:-.}" 2>/dev/null; type key_re >/dev/null 2>&1 || . "${0%/*}/../lib.sh"
  [ -n "${KEYRE:-}" ] || KEYRE=$(key_re "$(adapter_path . 2>/dev/null)")
  local n=${1%% *}
  case $n in "$skey"|"$skey"-*|"$(coord_name "$(find_root)")") return 1 ;; esac
  grep -oE "$KEYRE" <<<"$n" | grep -vxF -e "$skey" | head -1 | grep .
}
if [ -n "$task" ]; then
  # any task, chunk or review session: --set is a coordinator's (features/agent-settings.md); --handover (--self) stays
  # (a `session-status` command word, or bash/sh running it, with a --set word after it in the same simple command)
  while IFS= read -r p; do
    read -ra w <<<"$p"; b=${w[0]##*/} i=0
    if [[ $b == bash || $b == sh ]]; then i=1; while [[ ${w[i]:-} == -* ]]; do i=$((i + 1)); done; b=${w[i]##*/}; fi
    [[ $b == session-status || $b == swarm ]] || continue
    j=$((i + 2)); while [[ ${w[j]:-} == -* ]]; do j=$((j + 1)); done
    [[ " ${w[*]:1} " != *" --set "* && "${w[i+1]:-} ${w[j]:-}" != 'session set' ]] ||
      deny "Only a coordinator changes session settings (swarm session set): ask your coordinator." task-set
  done < <(scmds)
  # one that answers to a coordinator: a chunk, a review, keyed, or messaged (context-watch.sh's test for the reply
  # card; .card is gone after a compaction until the next PostToolUse, so a review doesn't rely on it)
  read -r _ key _ < "$k"; [ "$kind $key" != 'task -' ] || [ -e "${k%.kind}.card" ] || [ -e "${k%.kind}.msg" ] || exit 0
  if [ "$tool" = Bash ]; then
    [[ $cmd =~ claude ]] && [[ $cmd =~ --bg ]] && [ -n "$(starts "$cmd")" ] || exit 0
    deny "Worker rule: a task session starts no session (worker.md, Work a message gives you), by claude --bg (a start or a resume) either. Say in your report what needs one (what, why, whether it only reads): your coordinator starts it by the user's start mode. Your own handover at your context mark runs the command the hook prints." task-start
  fi
  # a card the user starts themselves: Desktop starts nothing for these two without a proposal_id (hand_off_to_session
  # always starts one; spawn_task only shows a chip, so a task's exits at the case above)
  [ "$tool" = mcp__ccd_session__start_session ] &&
    jq -e '.tool_input | (.initiation == "own_initiative" or .initiation == "offer") and (.proposal_id // "" | tostring | test("^\\s*$"))' <<<"$input" >/dev/null && exit 0
  deny "Worker rule: a task session starts no session (worker.md, Work a message gives you), by start_session or hand_off_to_session. Say in your report what needs one (what, why, whether it only reads): your coordinator starts it by the user's start mode. If the user asked you for it here, show them a card to start themselves: start_session with initiation \"own_initiative\" and no proposal_id." task-start
fi
# cd_ok: the two moves a Run needs (interfaces/app.md, Run clicked), each the whole command, its folder absolute and
# written out: into the folder of a handed command whose live claim this session holds, and back to the root this session
# started in. Not the root around cwd: after the first cd that is the command's folder, maybe a root of its own.
cd_ok() {
  local q=$'\'([^\'\n]+)\'|"([^"$`\\\n]+)"' d r f c sid
  local cre="^[[:blank:]]*cd[[:blank:]]+($q|([A-Za-z0-9._/@%+,:-]+))[[:blank:]]*\$"
  [[ $cmd =~ $cre ]] || return 1
  d=${BASH_REMATCH[2]}${BASH_REMATCH[3]}${BASH_REMATCH[4]}
  [[ $d == /* ]] && d=$(cd "$d" 2>/dev/null && pwd -P) || return 1
  r=$(cd "${CLAUDE_PROJECT_DIR:-${cwd:-.}}" 2>/dev/null && . "${0%/*}/../lib.sh" && find_root 2>/dev/null) && [ -n "$r" ] && [ "$d" = "$(cd "$r" && pwd -P)" ] && return 0
  sid=$(jq -r '.session_id // empty' <<<"$input"); [ -n "$sid" ] || return 1
  for f in "$HOME"/.cache/session-status/commands/*.claim; do
    [ -f "$f" ] && [ "$(jq -r '.owner // empty' "$f" 2>/dev/null)" = "$sid" ] || continue
    c=$(jq -r '.cwd // empty' "${f%.claim}.json" 2>/dev/null) && [[ $c == /* ]] && [ "$(cd "$c" 2>/dev/null && pwd -P)" = "$d" ] || continue
    case $(bash "${0%/*}/claim.sh" state "$f" | cut -f2) in live|own) return 0 ;; esac
  done
  return 1
}
if [ "$tool" = Bash ]; then
  # a command start that persists: not ( or $(…), a subshell's cd stays in it
  re=$'(^|[;&|{\n]|(^|[;&|{\n[:space:]])(then|do|else))[[:space:]]*(cd|pushd)([[:space:]]|$)'
  [ -n "$sa" ] || [[ ! $cmd =~ $re ]] || cd_ok ||
    deny "Coordinator rule: never cd in your shell, not later in a chain either; use absolute paths or git -C. The Bash tool keeps a cd across calls, and claude --bg then starts the new session in that folder, outside the project's settings. Run it again without the cd." cd
  # except --send-when-idle to a Gemini run (agy-run's record of NAME): that is how its relay goes (features/gemini.md)
  sws='[^[:space:];&|][[:space:]]+session[[:space:]]+send[[:space:]]'   # swarm (or a project's wrapper) session send, read with quotes dropped and lines joined
  gre='(--send-when-idle|[[:blank:]]session[[:blank:]]+send)[[:blank:]]+([A-Za-z0-9._-]+)'; gem=
  [[ $cmd =~ $gre ]] && [ -f "${XDG_CACHE_HOME:-$HOME/.cache}/session-status/agy/${BASH_REMATCH[2]}.meta" ] &&
    ! grep -qE -e 'claude[^;&|]*[[:space:]](--resume|-r)[[:space:]]' <<<"$cmd" && gem=1
  [ -z "$gem" ] && grep -q 'APPROVAL relayed from the user' <<<"$cmd" && { grep -qE -e '--send-when-idle|claude[^;&|]*[[:space:]](--resume|-r)[[:space:]]' <<<"$cmd" || grep -qE "$sws" <<<"${nc:-$cmd}"; } &&
    deny "Coordinator rule: a relay goes as a SendMessage once the session is reachable, never inside a resume prompt or a swarm session send text (relaying.md, Relaying): the worker's hook can't verify it there. Resume or wake the session without the relay block, then send the block with SendMessage." relay-resume
  if [ -z "$skey" ]; then
    # A plain relay (relaying.md): this plugin's session-status by its full path, --relay KEY [ACTION], one line, no
    # chain, pipe, redirection or substitution. It only prints a block verify-approval.sh passes, so it skips the
    # classifier, which reads a merge Action as the act.
    # shortcut: a path given quoted, with ~ or through a symlink isn't matched; it falls through to the classifier
    ss=$(cd "${0%/*}/../skills/orchestrating-sessions" 2>/dev/null && pwd) || ss=
    # [[:blank:]], never [[:space:]]: a newline between words would start a second command
    q=$'\'[^\'\n]*\'|"[^"$`\\\n]*"'
    re="[[:blank:]]+[A-Za-z0-9._-]+([[:blank:]]+($q|[A-Za-z0-9._/#:-]+))?[[:blank:]]*\$"
    r=${cmd#"${cmd%%[![:blank:]]*}"}
    [ -n "$ss" ] && [[ $r == "$ss/session-status "* && ${r#"$ss/session-status"} =~ ^[[:blank:]]+--relay$re ||
      $r == "$ss/swarm "* && ${r#"$ss/swarm"} =~ ^[[:blank:]]+approval[[:blank:]]+relay$re ]] &&
      jq -nc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", permissionDecisionReason: "a plain swarm approval relay (relaying.md)"}}'
    exit 0
  fi
  # A sub stops no other key's session: a `claude stop` whose target names another key.
  # shortcut: a target given by id isn't resolved to its name; resolve it if a sub stops another key's session by id
  [[ $cmd =~ claude[[:space:]]+stop[[:space:]]+([^[:space:]\;\&\|]+) ]] && o=$(other_key "${BASH_REMATCH[1]}") &&
    deny "Sub-coordinator rule: you stop only $skey's sessions; $o's belong to your parent: report it to your parent." sub-stop
  [[ $cmd =~ claude ]] && [[ $cmd =~ --bg ]] || exit 0
  # A sub starts only KEY's sessions: each `claude … --bg` command word's -n NAME starts `KEY-`, its prompt names KEY
  # at its start (first_key; a chunk's `Chunk: KEY/N` too, its first key, if any, being KEY; a plan file KEY-*.md's
  # `Chunk: KEY-*/N` under a `Session task:` line naming KEY) and isn't a `Coordinate`
  # (one level). A `claude --bg` inside `sh -c` or `eval` is refused (`!`).
  # shortcut: a `--resume ID` with no -n gets only the `Coordinate` check (the ID's key is in its transcript); check it if a sub misuses it
  starts=$(starts "$cmd")
  [ "$starts" != '!' ] || deny "Sub-coordinator rule: this command starts a session the guard can't read (an unclosed quote?). Start each of $skey's sessions with one plain claude --bg -n $skey-… '<first prompt>' command." sub-start
  [ -n "$starts" ] || exit 0
  [ -n "${KEYRE:-}" ] || { cd "${cwd:-.}" 2>/dev/null; . "${0%/*}/../lib.sh"; KEYRE=$(key_re "$(adapter_path . 2>/dev/null)"); }
  while IFS=$'\x1f' read -r -d $'\x1e' name res prompt; do
    fk=$(first_key "$prompt"); ck=$(chunk_of "$prompt") && ck=${ck% *} || ck=$fk
    { [ -z "$name" ] && [ -n "$res" ] && ! sub_key "$prompt" >/dev/null; } ||
    { [[ $name == "$skey"-* ]] && [[ $name != "$skey"-coordinator* ]] && { [ "$ck" = "$skey" ] || { [[ $ck == "$skey"-* ]] && [ "$fk" = "$skey" ]; }; } && { [ -z "$fk" ] || [ "$fk" = "$skey" ]; } &&
      ! sub_key "$prompt" >/dev/null; } ||
      deny "Sub-coordinator rule: you start only $skey's sessions, one level deep: name it $skey-<what> (-n), and begin its first prompt with \`Work on $skey:\`, \`Session task: $skey\` or the chunk prompt --plan --next prints; never a \`Coordinate\` prompt (a task that big is two tasks: report it to your parent). Another key's work goes to your parent coordinator." sub-start
  done <<<"$starts"
  exit 0
fi
if [ "$tool" = SendMessage ] || [ "$tool" = mcp__session-orchestration__reply ]; then
  # shortcut: a `to` given as a session id or uds: address isn't resolved to its name; resolve it if a sub misuses one
  [ -n "$skey" ] && o=$(other_key "$(jq -r '.tool_input.to // "" | strings' <<<"$input")") &&
    deny "Sub-coordinator rule: you message only $skey's sessions and your parent; $o's sessions are your parent's: report what they need to your parent (reply with no to)." sub-message
  exit 0
fi
if [[ $tool =~ ^mcp__ccd_session__(start_session|hand_off_to_session|spawn_task)$ ]]; then
  [ -z "$skey" ] || deny "Sub-coordinator rule: start $skey's sessions with claude --bg, never as Desktop sidebar sessions (archiving a Desktop session archives the side sessions it started)." sub-sidebar
  # a sub always runs as a background session: a sidebar one would take its chunks with it when archived
  jq -e '.tool_input.prompt // "" | strings | test("^\\s*Coordinate ")' <<<"$input" >/dev/null &&
    deny "Coordinator rule: start a sub-coordinator (a \`Coordinate KEY\` first prompt) with claude --bg, even under start.sidebar: archiving a Desktop session archives the side sessions it started, its chunks included (sessions.md, Sub-coordinators)." sidebar
  # NAME whole: `--started p` inside `--started p-v2` isn't p's successor; a hand-off is never the successor
  # shortcut: NAME is checked against the title, not this coordinator's own name; upgrade if a task ever carries that exact text
  [ "$tool" = mcp__ccd_session__start_session ] && jq -e '.tool_input | (.title // "" | strings) as $t | ($t | endswith("-next") and length > 5) and
    (.prompt // "" | strings | ($t | rtrimstr("-next")) as $n | split("--successor --started " + $n)[1:] + split("swarm coord successor started " + $n)[1:] | any(test("^([^A-Za-z0-9._-]|$)")))' <<<"$input" >/dev/null && exit 0
  ( l=$(cd "${0%/*}/.." 2>/dev/null && pwd)/lib.sh; cd "${cwd:-.}" 2>/dev/null && . "$l" && [ "$(config start.sidebar 2>/dev/null)" = true ] ) && exit 0
  deny "Coordinator rule: start a task with claude --bg (SKILL.md, Rules), never as a Desktop sidebar session: a sidebar session gets no status row, no idle notice, no resume after a restart and no stop, so you would lose sight of it (start_session, hand_off_to_session and a spawn_task chip all start one). Only start_session, and only for your successor: if this was your handover, run swarm coord successor again and pass the call it prints unchanged. If claude isn't on PATH, hand the user its install: curl -fsSL https://claude.ai/install.sh | bash. Only the user can allow sidebar tasks." sidebar
fi
[ -n "$path" ] || exit 0
here=$(cd "$(dirname "$0")" && pwd)
cd "${cwd:-.}" 2>/dev/null || exit 0
. "$here/../lib.sh"
root=$(find_root 2>/dev/null) && [ -n "$root" ] || exit 0
# realpath of a file that may not exist yet: like find_root's pwd -P, so /tmp and /private/tmp compare equal
real() { python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
path=$(real "$path") || exit 0
under() { [ -n "$2" ] && case $1 in "${2%/}"/*) true ;; *) false ;; esac; }
cd "$root" && ROOT=$root
abs() { local r=${1/#\~/$HOME}; case $r in '') ;; /*) real "$r" ;; *) real "$root/$r" ;; esac; }
memory() { local m; m=$(abs "$(memory_path)")
  [ -n "$m" ] && { [ "$path" = "$m" ] || under "$path" "$(dirname "$m")/memory"; }; }
# A sub changes only its own files in the replies folder (KEY.md, KEY-*.md: the plan, briefs, its handoff) and the
# project memory, wherever they live (the replies folder is often outside the root); anything else in the replies
# folder or the root is the parent's or a session's. Outside both: scratch, not the rule's business.
if [ -n "$skey" ]; then
  rp=$(abs "$(replies_path)")
  if under "$path" "$rp"; then case ${path#"$rp"/} in */*) ;; "$skey".md|"$skey"-*.md) exit 0 ;; esac
  elif memory; then exit 0
  else case $path in "$root"/*) ;; *) exit 0 ;; esac; fi
  deny "Sub-coordinator rule: the only files you change are $skey's in the replies folder ($skey.md, $skey-*.md: the plan, the briefs, your handoff $skey-coordinator.md) and the project memory. ${path/#"$HOME"/\~} is your parent's or a session's: send it to the session that owns it, or report it to your parent." sub-edit
fi
case $path in "$root"/*) ;; *) exit 0 ;; esac
if ! under "$path" "$root/.claude/worktrees" && ! under "$path" "$root/.worktrees"; then
  # .claude/ but its settings and hooks: those fixes are a session's too (SKILL.md, Rules)
  under "$path" "$root/.claude" && case ${path#"$root/.claude/"} in settings*.json|hooks/*) ;; *) exit 0 ;; esac
  under "$path" "$(abs "$(replies_path)")" && exit 0
  p=$(config pending.file 2>/dev/null) && [ -n "$p" ] && [ "$path" = "$(abs "$p")" ] && exit 0
  # the project memory (lib.sh memory_path: CLAUDE.md's "Project memory: `PATH`", project-memory's setup line)
  memory && exit 0
  # an untracked CLAUDE.md, AGENTS.md or CLAUDE.local.md at the root: no worktree has it, so no session can make the
  # edit. A new CLAUDE.md or AGENTS.md in a repo is a session's (its PR adds it); any other git error keeps the deny.
  f=${path#"$root"/}
  case $f in CLAUDE.md|AGENTS.md|CLAUDE.local.md)
    e=$(LC_ALL=C git ls-files --error-unmatch "$f" 2>&1 >/dev/null) ||
      case $e in *'not a git repository'*) exit 0 ;; *'did not match'*) { [ "$f" = CLAUDE.local.md ] || [ -e "$path" ]; } && exit 0 ;; esac ;;
  esac
fi
rp=$(abs "$(replies_path 2>/dev/null)"); rp=${rp/#"$HOME"/\~}
deny "Coordinator rule: the only files you change are the memory files, the handoff file, your handover and the replies folder${rp:+ ($rp)}, where a draft, a report or notes go (SKILL.md, Rules). ${path#"$root"/} is a session's to change, however small: give it to the session that owns it, or start one. A tracked CLAUDE.md or AGENTS.md, a settings or a hook change goes to a new session (one already running refuses it from a message); a rule for how the sessions work can go in the project memory instead, which you change yourself." edit
