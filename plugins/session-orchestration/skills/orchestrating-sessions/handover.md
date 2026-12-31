# Handing over the coordinator

The coordinator's rules for replacing itself. Read this at the context-watch hook's mark, at a
`Weekly limit:` line, before a restart, after a plugin update your session can't reload ([sessions.md](sessions.md),
Repeats and reloads). The successor's side: [successor.md](successor.md). The status command here is
`swarm`; each step prints the next. Flags in detail: [status-reference.md](status-reference.md#commands-in-detail).

In the coordinator app the handoff text replaces all of this, the note too (one that sets `SO_APP_NOTE=1` writes it from that text): the app starts your successor when it asks
for it, and handovers, successors, predecessors and context limits stay out of chat unless a handover failed or needs the user ([app.md](../../interfaces/app.md), Handover); `swarm coord successor` refuses.

A `Cache:` wake is not a handover: it says to re-arm the watcher and end the turn, which keeps the prompt cache warm
for about $0.08 when it arrives in time (before the 1-hour cache expires); a late wake pays the full cache write
(about $0.82), which is why the watcher skips it past 60 minutes idle or while the account is at its 5-hour limit.

Your handover note is kept fresh at turn ends after Start: past 100K context (with at least 25K growth since the Start turn) or 90% of this account's weekly limit, the Stop hook
asks you to bring it up to date, at most every 30 minutes. At the mark or a `Weekly limit:` line you only top it up.

Read `<replies>/coordinator-handover.md` if it exists (your predecessor's note: Write refuses a file you haven't read), then
overwrite it with the state that's in no file: live sessions worth knowing and what
each waits on, and why the restart. Pane asks and their answers carry over by themselves, but your successor's `swarm coord start`
lists an answer clicked before your note only when the note or the handoff file names its key: name each one you
haven't acted on yet ([relaying.md](relaying.md#the-relay-block)). An approval the user gave you in chat or
the question box that a session will still need: ask it again on the pane first. No rules, no handoff-file entries and no files to read: the next
coordinator's Start brings those, and each restated rule is re-sent on its every wake. A `path:N-M` spot you name is
pasted under the note in its `swarm coord start` (within 8000 characters with the note), so it reads none. Once that Write has
succeeded (not in the same batch of calls), start your successor:

1. `swarm coord successor` (`--account DIR` for the weekly-limit move): it opens a split of your own tab (a new
   tab when the terminal can't, or your tab isn't found) running an interactive
   session named `NAME-next` whose first prompt is only `You succeed "NAME" (ID8).` (the Start hook adds the coordinator role and the successor
   step), on the model and effort you run on, but at the effort of config `plan.models.coordinator` where that is set and names your model
   (no model found: config `plan.models.coordinator` for the account it starts under: `fable/medium` where `fable.accounts` lists it; remote control on with features.remote, ../../features/remote.md). It refuses while your handover note is missing or older than your start: write it (again, if your Write failed), then run it again. Nothing opened: hand the user the command it prints
   (`hand_command`, key `coordinator`). Where it prints a host call to make instead of opening a terminal (a host with
   app sessions, [interfaces/](../../interfaces/README.md)): make it; your host's doc, Handover, says what else this
   step and the next take. From here act on no message: forward each, text on stdin, with
   `swarm inbox add --from '<name> (<id8>)'`, run by its full path with a quoted heredoc (`<<'EOF'`), so the
   approval hook reads the text as text even when it quotes a merge. What the user types to you, answer yourself
   until the successor runs; from then on forward it too, and answer in one line that the successor has it and to type
   there (an approval has to be given there: the inbox carries none). Once it runs, the guard refuses your other
   commands and messages and your watcher wakes you only if it never comes up. If the user says it is gone, and that
   session is closed, `swarm coord start` takes the project back.
2. Started (it says `started`): in the same turn (a wake on your near-full context costs about a dollar), stop your
   watcher, forward what came meanwhile, arm `swarm coord await started` (Bash, background), then, last, call `name_session`
   with what `swarm session prev-name --title` prints (`NAME-prev-K`; it titles your tab too) and end your turn.
   The rename lands then. Replies queue in the coordinator inbox until the successor runs `swarm coord start`, and reach it
   from then on; it takes `NAME` and closes your terminal once your turn has ended (or, in the background, stops you), which ends the wait unwoken. A message
   that still reaches you: forward it and end your turn. **`swarm coord await started` wakes you** only when no session took
   `NAME` in 15 minutes (the successor sits on a prompt, or never started): tell the user, then run
   `swarm coord successor` again as `NAME-prev-K`. It starts a new one (step 2 again), or, when `NAME-next`
   runs after all, says to arm `swarm coord await ready` (step 3's wake on).
3. Anything else (a command handed to the user, a host call): once a host call has answered with a started session or a
   card (never in the same response; refused by auto mode's check: your host's doc, Handover), arm
   `swarm coord await ready` (Bash, background) and end your turn, since no successor runs yet. When it wakes you: stop your watcher, forward what came meanwhile, do what it
   says for the sessions you started, and run `swarm coord successor done`. Last, call `name_session` with
   what `swarm session prev-name --title` prints and end your turn: the rename lands then, and your terminal
   closes once you are idle (an app session's end: your host's doc, Handover).
