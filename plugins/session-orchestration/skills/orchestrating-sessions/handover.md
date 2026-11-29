# Handing over the coordinator

The coordinator's rules for replacing itself. Read this at the context-watch hook's mark, at a `Weekly limit:` line,
before a restart, after a plugin update your session can't reload ([sessions.md](sessions.md), Repeats and reloads).
The successor's side: [successor.md](successor.md). The status command here is
`session-status`; each step prints the next. Flags in detail: [status-reference.md](status-reference.md#commands-in-detail).

Overwrite `<replies>/coordinator-handover.md` with the state that's in no file: live sessions worth knowing and what
each waits on, and why the restart. Pane asks and their answers carry over by themselves, but your successor's `--start`
lists an answer clicked before your note only when the note or the handoff file names its key: name each one you
haven't acted on yet ([relaying.md](relaying.md#the-relay-block)). An approval the user gave you in chat or
the question box that a session will still need: ask it again on the pane first. No rules and no files to read: the next
coordinator's Start reads those, and each restated rule is re-sent on its every wake. A `path:N-M` spot you name is
pasted under the note in its `--start` (within 8000 characters with the note), so it reads none. Then start your successor:

1. `session-status --successor` (`--account DIR` for the weekly-limit move): it opens a split of your own tab (a new
   tab when the terminal can't, or your tab isn't found) running an interactive
   `claude --model M --effort E [--remote-control] -n NAME-next 'Act as a coordinator. You succeed …'`, on the model and effort you run on
   (else config `plan.models.coordinator` for the account it starts under: `fable/medium` where `fable.accounts` lists it; `--remote-control` with features.remote on, ../../features/remote.md). It refuses while your handover note is missing or older than your start: write it (again, if your Write failed), then run it again. Nothing opened: hand the user the command it prints
   (`hand_command`, key `coordinator`). In Claude Code Desktop it prints a `start_session` call instead, so the
   successor is an app session in the sidebar: make it, and leave your pin and your archiving to it (archiving
   yourself takes it with you). Then arm `--await ready` (Bash, background) and end your turn. From here act
   on no message: forward each, text on stdin, with `session-status --inbox-add --from '<name> (<id8>)'`, run by its
   full path with a quoted heredoc (`<<'EOF'`), so the approval hook reads the text as text even when it quotes a merge.
2. When `--await ready` wakes you: stop your watcher (TaskStop), forward what came meanwhile, in Desktop detach the
   sessions you started as it says (the app archives a session's idle side sessions with it, and only you can detach
   yours), and run `session-status --successor --done`. Last, call `name_session` with what
   `session-status --prev-name --title` prints (`NAME-prev-K`; it titles your tab too, and in Desktop its result names
   the sidebar title's call) and end your turn: the rename lands then, and your terminal closes once you are idle.
