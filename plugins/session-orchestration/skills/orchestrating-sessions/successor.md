# Succeeding a coordinator

Your first prompt says `You succeed "NAME"`: the coordinator NAME handed over to you ([handover.md](handover.md) is
its side). Each step's `session-status` prints the next; flags: [status-reference.md](status-reference.md#commands-in-detail).

Your name is `NAME-next`. In Desktop your first prompt says to run `session-status --successor --started NAME` first:
it records your id, so you count as `NAME-next` even when the app named you otherwise. Run Start as usual (your first
prompt brings its Start context as any coordinator's does; `open_pane` keeps your name while the old one holds `NAME`), then
arm `--await name` (Bash, background), your one wait. It wakes you when `NAME` is free and the old coordinator is idle and done forwarding,
having closed its tab (only its split, when the tab has others, as when you opened as a split of its tab; when it runs in the background, the tab it was moved
out of, or a `claude attach` to it). Then call `name_session` with `NAME`, as its last line says, and tell the user
what was left open, if anything. In Desktop it closes nothing and says how to finish the old one: check it holds no
other side session (one it still holds keeps it unarchived, for the user), detach from it, take its pin, archive it.

- Your wait ends only on its step (or a refusal or timeout); coordinator inbox entries that came meanwhile print after
  its outcome: act on each, then mark it read (`session-status --inbox --read N`).
- The note's blockers (a login out, a session stuck, a PR failing) are claims from when it was written: check each
  against `--start`'s output (a login: whether its source's notices line still starts `(failed)`; a session: its
  row) before you tell the user, and drop the ones that cleared.
- A live session other than the one you succeed holds `NAME` (`open_pane` says so): stop and ask the user.
- An `--await` that times out: check the other coordinator (`--activity`), then re-arm or finish by hand.
