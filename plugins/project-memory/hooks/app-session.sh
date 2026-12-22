# Sourced by no-question-box.sh and bg-compound.sh. app: this hook runs in a hivemind app session: SO_HOST=app,
# and the CLI running the hook (its first ancestor that isn't a shell) is a child of SO_APP_PID, the app's node
# process. A claude a session starts from its Bash inherits both, but its parent is that shell, and no one answers its
# prompts, so it isn't one. Same check as session-orchestration's grants.sh app_hosted (a separate plugin: keep both in step).
app() {
  local p=$PPID c
  [ "${SO_HOST:-}" = app ] && [[ ${SO_APP_PID:-} =~ ^[0-9]+$ ]] || return 1
  # Node 24 on Linux names its main thread, so ps shows MainThread there
  c=$(ps -o comm= -p "$SO_APP_PID" 2>/dev/null) && [[ ${c##*/} =~ ^(node|MainThread)$ ]] || return 1
  while [[ $p =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ] && c=$(ps -o comm= -p "$p" 2>/dev/null) && [[ ${c##*/} =~ ^-?(sh|bash|zsh|dash|g?timeout)$ ]]; do
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
  done
  [[ $p =~ ^[0-9]+$ ]] && [ "$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')" = "$SO_APP_PID" ]
}
