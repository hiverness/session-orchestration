#!/bin/sh
# push-guard.sh REMOTE URL (the refs on stdin): git's pre-push hook in agy-run's runs. agy-run passes it by environment
# (push_env), so git runs it however deep in scripts a push is, beside the project's own hooks. It refuses a push to
# main, master or the branch the remote's HEAD names, and any push when the remote doesn't answer that.
# A local folder that is none of the run's own remotes (SO_AGY_REMOTES, their git dirs) is a test's throwaway: it passes.
if [ -n "${SO_AGY_REMOTES+x}" ] && d=$(env -u GIT_DIR git -C "${2#file://}" rev-parse --absolute-git-dir 2>/dev/null) &&
  ! printf '%s\n' "$SO_AGY_REMOTES" | grep -qxF -- "$d"; then exit 0; fi
h=$(git ls-remote --symref "$2" HEAD </dev/null 2>/dev/null) ||
  { echo "push guard: refused: can't read the remote's default branch, so this push may be to it" >&2; exit 1; }
h=$(printf '%s\n' "$h" | sed -n 's/^ref: \(.*\)	HEAD$/\1/p')
while read -r l; do
  r=${l% *} r=${r##* }   # the last word but one: the first, the source as typed, may hold spaces (HEAD@{1 day ago})
  case $r in refs/heads/main|refs/heads/master|"${h:-refs/heads/main}")
    echo "push guard: refused: a push to $r. A Gemini run never pushes to the default branch: push your own branch and open a pull request" >&2; exit 1 ;;
  esac
done
