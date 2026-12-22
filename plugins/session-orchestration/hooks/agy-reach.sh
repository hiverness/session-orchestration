# agy-reach.sh: sourced by agy-gate.sh --host. Does the command push to the default branch, force or delete a remote
# branch, or delete anything outside the role's worktree? `reach FILE` reads agy-deny.awk's records (its header names
# them), with agy-gate.sh's $wt, $cwd and deny(): it puts what the user must approve in $reach, and denies what it can't
# read (a variable, $(…), xargs). It runs only git commands that read.
# A cd that may have failed leaves two folders a later command may run in, and the current branch the same way after a
# checkout: each is a list, one a line (`?`: unknown; `@`: the branch checked out now), and every entry is judged.
# shortcut: read as text, in order: a function called later, a loop that changes folder after it deletes, a link the same command makes and
# the rest of features/gemini.md's list get past; read those if a role is ever seen doing it.
nl=$'\n' us=$'\037' reach=
want() { [[ $reach == *"$1"* ]] || [ ${#reach} -gt 600 ] || reach=${reach:+$reach }$1; }
unsure() { deny "agy-gate.sh can't tell $1, so this command is blocked: run it as plain commands with the path or branch written out (no variable, \$(…), xargs or {a,b})"; }
# join LIST LIST: both, each line once, in $R
join() {
  local x; R=$1
  while IFS= read -r x; do [ -z "$x" ] || [[ $nl$R$nl == *"$nl$x$nl"* ]] || R=${R:+$R$nl}$x; done <<<"$2"
}
# folders LIST LIST: join, but past 16 folders just `?` (each one costs every later command a check)
folders() { join "$1" "$2"; local x=${R//[!$nl]/}; [ "${#x}" -lt 16 ] || R='?'; }
# lit WORD DIR: the absolute path WORD names in DIR, in $P; 1 when only the shell knows
lit() {
  P=$1
  case $P in
    '~'|'~/'*) P=$HOME${P#\~} ;;
    '~'*) P=/$P ;;   # another user's home
    '$HOME'|'$HOME/'*) P=$HOME${P#\$HOME} ;;
    '$PWD'|'$PWD/'*) P=$2${P#\$PWD} ;;
  esac
  [[ $P != *'$'* ]] || return 1
  [[ ! $P =~ \{.*(,|\.\.).*\} ]] || [[ $P != */* && $P != *..* && $P != *'~'* ]] || return 1
  [[ $P = /* ]] || P=$2/$P
  [[ $P = /* ]]
}
# norm PATH: `..` taken as text, as cd does, in $R
norm() {
  local rest=${1#/}/ c; R=
  while [ -n "$rest" ]; do
    c=${rest%%/*} rest=${rest#*/}
    case $c in ''|.) ;; ..) R=${R%/*} ;; *) R=$R/$c ;; esac
  done
  R=${R:-/}
}
# phys PATH [FOLLOW]: the path with its links followed (the last part's only before a / or with FOLLOW), in $R. The path
# need not exist.
phys() {
  local rest=${1#/} c more t n=0
  R=
  while [ -n "$rest" ]; do
    c=${rest%%/*} more=
    if [[ $rest == */* ]]; then more=1 rest=${rest#*/}; else rest=; fi
    case $c in ''|.) continue ;; ..) R=${R%/*}; continue ;; esac
    if [ -n "$more${2:-}" ] && [ -L "$R/$c" ]; then
      n=$((n + 1)); [ "$n" -le 40 ] || { R=/; return 0; }
      t=$(readlink "$R/$c") || { R=/; return 0; }
      [[ $t != /* ]] || R=
      rest=$t${more:+/$rest}
    else R=$R/$c
    fi
  done
  R=${R:-/}
}
outside() { want "Deletes outside the role's worktree: ${1:0:200}."; }
# gone WORD DIR: WORD is deleted, by a command run in DIR
gone() {
  local m
  lit "$1" "$2" || unsure "where the deleted \"${1:0:100}\" is"
  phys "$P"; [[ $R == "$W"/* ]] || { outside "$R"; return 0; }
  # a pattern before a / may match a link that leads out
  [[ $P == *[*?[]*/* ]] || return 0
  while IFS= read -r m; do
    phys "$m"; [[ $R == "$W"/* ]] || { outside "$R"; return 0; }
  done < <(compgen -G "$P")
}
g() { (cd "$gd" 2>/dev/null && exec git ${ga[@]+"${ga[@]}"} "$@" 2>/dev/null </dev/null); }
# branches: the names HEAD may have when a command runs in $gd, in $R (empty: detached)
branches() {
  local h all=
  while IFS= read -r h; do
    case $h in
      '') continue ;;
      @) h=$(g symbolic-ref -q --short HEAD) || h= ;;
      -) h=$(g rev-parse --abbrev-ref '@{-1}') || unsure "which branch is checked out" ;;
      *'$'*) unsure "which branch is checked out" ;;
    esac
    join "$all" "$h"; all=$R
  done <<<"$H"
  R=$all
}
# lands BRANCH: a push updates BRANCH; ask when it is a remote's default
lands() {
  local b=${1#refs/} d; b=${b#heads/}
  case $b in main|master) want "Pushes to the default branch $b."; return 0 ;; esac
  while IFS= read -r d; do
    d=${d#refs/remotes/}; [ -z "$d" ] || [ "${d#*/}" != "$b" ] || want "Pushes to the default branch $b."
  done <<<"$defaults"
}
# lands_from BRANCH: a push of the local BRANCH that names no destination
lands_from() {
  local up
  lands "$1"
  case $pushdef in upstream|tracking) up=$(g config --get "branch.${1#refs/heads/}.merge") && lands "$up" || : ;; esac
}
# pushes ARG…: git push with these arguments, run in $gd
pushes() {
  local a dash= remote= specs=() s b dst defaults pushdef
  [ -z "$conf" ] || want "Pushes with git config set in the same command, so it may reach the default branch."
  while [ $# -gt 0 ]; do
    a=$1; shift
    if [ -z "$dash" ] && [[ $a = -?* ]]; then
      case $a in
        --) dash=1 ;;
        --al*|--b*|--m*) want "Pushes every branch (${a:0:40}), the default one too." ;;
        --for*) want "Force-pushes." ;;
        --de*|--pru*) want "Deletes remote branches (${a:0:40})." ;;
        --*=*) ;;
        --rep*|--rec*|--ex*|--pu*) [ $# = 0 ] || shift ;;   # their value
        --*) ;;
        *) [[ ! $a =~ ^-[^o]*f ]] || want "Force-pushes."
           [[ ! $a =~ ^-[^o]*d ]] || want "Deletes remote branches ($a)."
           [[ ! $a =~ ^-[^o]*o$ ]] || [ $# = 0 ] || shift ;;
      esac
    elif [ -z "$remote" ]; then remote=$a
    else specs+=("$a")
    fi
  done
  [ "$gd" != '?' ] || unsure "which folder this push runs in"
  defaults=$(g for-each-ref --format='%(symref)' 'refs/remotes/*/HEAD') || defaults=
  pushdef=$(g config --get push.default) || pushdef=
  for s in "$remote" ${specs[@]+"${specs[@]}"}; do
    [[ $s != *['${']* ]] || { [ -n "$reach" ] || unsure "what \"${s:0:100}\" in this push is"; return 0; }
  done
  dst=
  for s in ${specs[@]+"${specs[@]}"}; do
    [[ $s != +* ]] || { want "Force-pushes."; s=${s#+}; }
    case $s in
      :) want "Pushes every branch the remote has too (:), the default one too." ;;
      :*) want "Deletes the remote branch ${s#:}."; lands "${s#:}" ;;
      *:) want "Pushes to a branch it doesn't name ($s)." ;;
      *'*'*) want "Pushes every branch $s matches, maybe the default one." ;;
      *:HEAD|*:@) want "Pushes to the remote's HEAD, its default branch." ;;
      *:*) lands "${s##*:}" ;;
      *) dst="$dst$nl$s" ;;
    esac
  done
  [ ${#specs[@]} = 0 ] || [ -n "$dst" ] || return 0
  # no destination named: the remote's config, or the branch's own name
  [ -z "$(g config --get-regexp '^remote\..*\.(push|mirror)$')" ] || want "Pushes where the remote's push config says, maybe the default branch."
  [ ${#specs[@]} != 0 ] || dst=HEAD
  while IFS= read -r s; do
    case $s in
      '') continue ;;
      HEAD|@)
        g rev-parse --git-dir >/dev/null || { want "Pushes the current branch of ${gd:0:200}, which has no repository yet: it may be the default one."; continue; }
        [ "$pushdef" != matching ] || [ ${#specs[@]} != 0 ] || want "Pushes every branch the remote has too (push.default matching)."
        branches
        while IFS= read -r b; do [ -z "$b" ] || lands_from "$b"; done <<<"$R" ;;
      *) lands_from "$s" ;;
    esac
  done <<<"$dst"
}
# drops SUB ARG…: a git command that deletes files, branches or stashes (elsewhere, that is another task's work)
drops() {
  local s=$1 re; shift
  case $s in
    rm|checkout|restore|gc|prune|filter-branch|filter-repo) return 0 ;;
    clean) ! grep -qxE -- '-[dfxXq]*n[dfxXq]*|--dry-run' < <(printf '%s\n' "$@"); return ;;
    reset) re='--(hard|merge|keep)' ;;
    switch) re='-[a-zA-Z]*[fC][a-zA-Z]*|--(force|discard-changes|force-create)' ;;
    stash) case ${1:-} in list|show|create|store) return 1 ;; *) return 0 ;; esac ;;   # (even a plain one takes the changes away)
    rebase|merge|cherry-pick|revert|am) re='--(abort|skip|quit)' ;;
    worktree) re='remove|prune|move' ;;
    branch|tag) re='-[a-zA-Z]*[dDfMC][a-zA-Z]*|--(delete|force)' ;;
    update-ref) re='-d|--stdin' ;;
    reflog) re='expire|delete' ;;
    *) return 1 ;;
  esac
  grep -qxE -- "$re" < <(printf '%s\n' "$@")
}
# moves SUB ARG…: what HEAD may be after it, in $H
moves() {
  local s=$1 a new= track= names= prev= n=0; shift
  if [ "$s" = rebase ]; then   # git rebase UPSTREAM BRANCH checks BRANCH out
    for a in "$@"; do
      case $prev in --onto|-s|-X|-x|--exec|--strategy|--strategy-option) prev=; continue ;; esac
      prev=$a
      case $a in --root) n=$((n + 1)) ;; -*) ;; *) n=$((n + 1)); [ "$n" -lt 2 ] || { join "$H" "${a#refs/heads/}"; H=$R; } ;; esac
    done
    return 0
  fi
  case $s in checkout|switch|symbolic-ref) ;; branch) [[ " $* " =~ \ (-[mM]|--move)\  ]] || return 0 ;; *) return 0 ;; esac
  for a in "$@"; do
    n=$((n + 1))
    if [ "$a" = -- ]; then [ "$n" = $# ] || return 0; break; fi   # files after it
    case $prev in --create|--force-create|--orphan) new=$a ;; esac
    [[ ! $prev =~ ^-[a-zA-Z]*[bBcC]$ ]] || new=$a
    case $a in
      -t|--track*) track=1 ;;
      -) names=$names$nl-$nl$HS ;;   # (HS: one this command left)
      --*=*) names=$names$nl${a#*=} ;;
      -*) [[ ! $a =~ ^-[qftmpd]*[bBcC](.+)$ ]] || names=$names$nl${BASH_REMATCH[1]} ;;
      *'@{'*) names=$names$nl'$' ;;
      *) names=$names$nl${a#refs/heads/} ;;
    esac
    prev=$a
  done
  if [ -n "$new" ] && [ "$s" != branch ]; then H=$new; return 0; fi
  [ -z "$track" ] || names=$names$nl${names##*/}
  join "$H" "$names"; H=$R
}
# git_in DIR ARG…: git run in DIR
git_in() {
  local gd=$1 ga=() conf=$CONF where= a sub n; shift
  while [ $# -gt 0 ]; do
    a=$1
    case $a in
      -C) lit "${2:-.}" "$gd" && gd=$P || gd='?'; shift ;;
      --git-dir|--work-tree|--git-dir=*|--work-tree=*)
        [[ $a = *=* ]] && n=${a#*=} || { n=${2:-}; shift; }
        lit "$n" "$gd" || P='?'
        where=$where$nl$P ga+=("${a%%=*}=$P") ;;
      -c|--config-env|--config-env=*)
        [[ $a = *=* ]] && n=${a#*=} || { n=${2:-}; shift; }
        n=$(tr '[:upper:]' '[:lower:]' <<<"$n")
        case ${n%%=*} in alias.*|*'$'*) unsure "what git runs with -c $n" ;; push.*|remote.*|branch.*|url.*|include*) conf=1 ;; esac ;;
      --namespace|--attr-source|--super-prefix) shift ;;
      -*) ;;
      *) break ;;
    esac
    [ $# = 0 ] || shift
  done
  where=$gd$where
  [ $# -gt 0 ] || return 0
  sub=$1; shift
  [[ $sub != *'$'* ]] || unsure "which git command this is"
  [[ $sub != *[[:upper:]]* ]] || sub=$(tr '[:upper:]' '[:lower:]' <<<"$sub")   # (macOS finds git PUSH)
  case $sub in
    push|send-pack) pushes "$@"; return 0 ;;
    config)
      n=0; for a in "$@"; do [[ $a = -* || $a = get ]] || n=$((n + 1)); done
      [ "$n" -lt 2 ] || [[ ! " $(tr '[:upper:]' '[:lower:]' <<<"$*") " =~ \ (push|remote|branch|url|alias|include|includeif)\. ]] || CONF=1
      return 0 ;;
    status|log|diff|show|add|commit|fetch|pull|rev-parse|ls-files|grep|blame|remote|init|clone) return 0 ;;
  esac
  [ "${ALIAS:-0}" -lt 9 ] || unsure "what the git alias $sub runs"
  if [ "$gd" != '?' ] && a=$(g config --get "alias.$sub"); then
    if [[ $a = '!'* || $a = *[\"\'\\]* ]]; then
      [[ ! $a =~ (^|[^a-z-])(push|clean|rm|reset|delete|worktree|checkout|switch|restore|stash|branch)([^a-z-]|$) ]] || unsure "what the git alias $sub runs"
      return 0
    fi
    local words; read -ra words <<<"$a"
    ALIAS=$((${ALIAS:-0} + 1)) git_in "$gd" ${ga[@]+"${ga[@]}"} "${words[@]}" "$@"; return 0
  fi
  if drops "$sub" "$@"; then
    while IFS= read -r a; do
      [ "$a" != '?' ] || unsure "which folder this git $sub runs in"
      phys "$a" 1; [[ $R/ == "$W"/* ]] || outside "git $sub in $R"
    done <<<"$where"
    if [ "$sub" = worktree ]; then
      n=
      for a in "$@"; do
        case $a in remove|move) n=$a; continue ;; -*) continue ;; esac
        [ -n "$n" ] || continue
        gone "$a" "$gd"; [ -d "$P" ] || outside "the worktree $a"   # (git also takes the end of another's path)
        break
      done
    fi
  fi
  moves "$sub" "$@"
}
# reach_pass FILE: every record once, from the folders $D and branches $H
reach_pass() {
  local line type w=() d x new n=0 SD=() SB=() B=$D HB=$H start=1 sure old= rm=
  while IFS= read -r line <&3; do
    IFS=$us read -ra w <<<"$line"; type=${w[0]:-}
    case $type in
      '(') SD[n]=$D SB[n]=$B; n=$((n + 1)); B=$D start=1 ;;
      ')') [ "$n" = 0 ] || { n=$((n - 1)); D=${SD[n]} B=${SB[n]}; }   # (a checkout in it stays)
         join "$HB" "$H"; HB=$R start= ;;
      A) start= ;;
      E) # a cd before a | or & ran in a subshell
         case ${w[1]:-} in '|'|'&') folders "$B" "$old"; B=$R start= ;; *) start=1 ;; esac
         old=; folders "$D" "$B"; D=$R B=$R; join "$H" "$HB"; H=$R HB=$R ;;
      Q|V) D=$S B=$S H=$HS HB=$HS n=0 start= texts=1; [ "$type" = Q ] || evals=1 ;;
      C|c)
        new= sure=; [ "$type" = c ] || [ -z "$start" ] || [ -n "$rm" ] || sure=${w[3]:-}
        while IFS= read -r d; do
          if [ "${w[1]:-}" = - ]; then R=$S
          elif ! lit "${w[1]:-}" "$d"; then R='?'
          elif [ -n "${w[2]:-}" ]; then phys "$P" 1
          else norm "$P"
          fi
          [ -d "$R" ] && [ -x "$R" ] || sure=
          folders "$new" "$R"; new=$R
        done <<<"$D"
        [ "$type" = C ] || { folders "$D" "$new"; new=$R; }
        D=$new
        [ -z "$sure" ] || { old=$B B=$D; }   # it can't fail: no later command runs in the folder before it
        folders "$S" "$D"; S=$R; join "$H" @; H=$R start= ;;
      D) rm=1; while IFS= read -r d; do for x in "${w[@]:1}"; do gone "$x" "$d"; done; done <<<"$D" ;;
      G) rm=1; while IFS= read -r d; do git_in "$d" "${w[@]:1}"; done <<<"$D"
         join "$HS" "$H"; HS=$R ;;
    esac
  done 3< "$1"
  return 0
}
reach() {
  local W R P H=@ HS=@ CONF= D=$cwd S=$cwd texts= evals=
  phys "$wt" 1; W=$R
  reach_pass "$1"
  # a shell's text is read last but runs in its place: again, with the branches, config and (eval) folders it leaves
  if [ -n "$evals" ] || { [ -n "$texts" ] && [ "$HS$CONF" != @ ]; }; then
    H=$HS D=$cwd; [ -z "$evals" ] || D=$S
    reach_pass "$1"
  fi
  return 0
}
