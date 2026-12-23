# Succeeding a coordinator

Your first prompt says `You succeed "NAME" (ID8).` (the Start hook adds that you are a coordinator and end your Start
with this step): the coordinator NAME handed over to you ([handover.md](handover.md) is
its side). Each step's `swarm` prints the next; flags: [status-reference.md](status-reference.md#commands-in-detail).

Your name is `NAME-next`. A first prompt that says to run `swarm coord successor started NAME` first (a host
with app sessions, [interfaces/](../../interfaces/README.md)): run it first, so you count as `NAME-next` whatever the
host named you. Run Start as usual (its first tool search loads `name_session` beside `open_pane`, and the hook's Start
context carries this file; `open_pane` keeps your name while the old one holds `NAME`, and gives you `NAME` once it
renamed itself, which it does in the turn that started you from its terminal): its last batch arms `swarm coord await
name` as written (no `swarm coord successor`, no NAME: it finds both itself; Bash, background), your one wait, beside the
watcher. It wakes you when `NAME` is free and the old coordinator's done stamp is there and its turn has ended (idle, or renamed with only its own `swarm coord await started` running), having closed
its tab (only its split, when the tab has others, as when you opened as a
split of its tab; when it runs in the background, the tab it was moved out of, or an attach to it, and it stops that
background session). On its wake with
exit 0, call `name_session` with `NAME` when its output says to (not when you hold `NAME` already) and Read its output
in one batch, then tell the user what was left open, if
anything. Any other exit (1 timeout, 2 the done stamp names you): Read the output first. On a host with app sessions
it closes nothing and prints the steps to finish the old one instead, in batches: make each batch's calls together,
the next once they have answered (your host's doc, Succeeding).

- Your wait ends only on its step (or a refusal or timeout); coordinator inbox entries that came meanwhile print after
  its outcome: act on each, then mark it read (`swarm inbox read N`).
- `swarm coord start` prints the note and the handoff file: Read neither.
- The note's blockers (a login out, a session stuck, a PR failing) are claims from when it was written: check each
  against `swarm coord start`'s output (a login: whether its source's notices line still starts `(failed)`; a session: its
  row) before you tell the user, and drop the ones that cleared.
- A live session other than the one you succeed holds `NAME` (`open_pane` says so): stop and ask the user.
- An `swarm coord await` that times out: check the other coordinator (`swarm status activity`), then re-arm or finish by hand.
