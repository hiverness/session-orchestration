# Feature: phone inbox

> **Start**: nothing to do. Set it up only when the user asks: read phone-inbox.md (the orchestrating-sessions skill).
> **Read when**: the user asks to answer approvals from their phone, or says they answered on it.

The phone inbox shows the coordinator's open approval asks on the user's phone and takes their answers there. The
coordinator's part (what to publish, which tool to call) is in the orchestrating-sessions skill's `phone-inbox.md`.

It is off by default. The user turns it on in their person config, `{"features":{"phone_inbox":true}}` (a repo file
can't set it). The session reads it at `open_pane`. Until then, and while it is off, `phone_setup` with a URL and
`phone_answers` answer `Phone inbox: features.phone_inbox is off, or not read yet: open_pane reads it. …` and the sweep
doesn't run. `phone_setup ""` still works, so a page set up before the feature was turned off can be cleared.

## Requirements

Node 20 or later on the PATH, with WebCrypto as a global (tested with 22). The plugin checks each phone answer's
signature with `hooks/verify-sig.mjs` run by `node`. `phone_setup` runs it once on a known signature before it stores
anything, and refuses with `phone_setup: node 20 or later must be on PATH: …` when that fails.

## How it works

A private claude.ai page, the plugin's `phone-inbox/inbox.html`, is published unchanged with the Artifact tool
(capabilities `{db:{}, user:{}}`). It shows the open asks and writes signed answers into its database. The
coordinator's hooks module reads and writes that database itself, with no model turn, and submits a phone answer
exactly as a pane click: the coordinator receives the ordinary prompt `Approval pane answer for KEY: OPTION. Asked:
QUESTION`, ending ` Action: …` or ` Starts: …` like a click's, and relays and their verification work unchanged. A
phone answer writes no grant (a click's Yes on an ask with a session does), so its relay goes the relay-block way.

The phone shows an ask's action and session as the pane does (`action …`, and `Runs in: …` or `Starts, may land its
PR: …`). The signed answer covers the time the ask was queued and a sha256 of everything the phone drew of it: the
question, the details as cut, the target, the options, the action and the session. So an answer is refused `withdrawn
or changed` when the ask changed since the phone showed it (the same key and question queued again with other details,
options, action or session keeps its id and time), or when its id now belongs to a later ask.

## What is sent to the page

The coordinator's hooks module sends only this to the page's database:

- the project's document, whose id is the first 16 hex characters of the sha256 of the project's full path, unsalted
  (anyone who can guess the path can check it). The answer queries and the phone's answer rows carry the same id;
- in it, the project folder's name, and when it last wrote. The sweep writes the document again once its last write
  is over 15 minutes old, even with nothing new. So the phone's `as of HH:MM` is when the coordinator last checked in,
  and a time well over 15 minutes old means it no longer does;
- each mirrored ask's id, the time it was queued, key, question, options, details (cut at 4000 characters), target,
  action and session;
- the name and state of each of this project's sessions, one line each (`api — working`): no other project's sessions,
  no ids, paths or what a session is doing;
- the sweep's marks on answer rows (`queued`, `delivered`, or `refused` with its reason, and `resultAt`, when it
  marked the row) and on pairing requests (`state`, `paired` or `rejected`, and `stateAt`, when it decided);
- when `phone_setup ""` turns the inbox off: the project's document once more, with no asks, no activity and `off:
  true`, and the mark `refused` with the reason `inbox off` on the project's answer rows still waiting. The phone then
  says `The phone inbox is off for this project`. A live coordinator with no asks writes no `off`, and the phone says
  there is nothing to answer.

Nothing else is sent. The page is a private claude.ai artifact, kept by claude.ai under the user's account.

Two tools, both coordinator only:

- `phone_setup {url}` stores the page URL (per account, in the plugin's store), mirrors the asks at once, and checks
  that the published page is exactly the plugin's `inbox.html` (see "The page check" below). If it isn't: `The page at
  <url> isn't the plugin's inbox.html: republish it from the plugin (phone-inbox.md), then call phone_setup again.`
  If the page can't be read back: `Couldn't read the page at <url> back (<why>): check the URL, then call phone_setup
  again.` It needs the coordinator pane open in this session and otherwise refuses with `phone_setup: open the
  coordinator pane first (open_pane).` `phone_setup` with `""` turns the phone inbox off. It clears the project from
  the page first ("What is sent to the page"), then drops the URL. When the page can't be cleared, or a mirror write
  is still under way after 5 seconds, the inbox goes off all the same and the tool says `Phone inbox off, but the page
  at <url> isn't cleared (<why>): … To clear it, call phone_setup "" again.` That call clears the page `phone_setup`
  last accepted. A page that is gone, or that this account can no longer open, has nothing on it to clear (both the
  write and a read of the page are refused as `no such artifact, collection, or document`): the tool says `Phone inbox
  off. The page at <url> is gone, or this account can no longer open it …`, and `phone_setup` forgets that page and
  the phones paired through it, so a new page starts with no paired phone. It needs no pane, and it works with
  `features.phone_inbox` off too, since it only removes things.
  The phone state is per account, so only the project's coordinator may call it, `""` included: any other session gets
  `phone_setup: only the project's coordinator sets up or turns off the phone inbox.`
  Moving an existing pin (another URL, or the same URL with another version) stores nothing at once. The pane's Phone
  section shows `Move the phone page to <url>? This unpairs every phone.` with Move page and Keep, and the tool says
  so. Move page runs the move if the page is still the same; Keep drops it. The first setup needs no confirm. A plugin
  reload in between drops the request: Move page then moves nothing, and the Phone line says to call `phone_setup`
  again.
- `phone_answers` takes no input. The engine refuses a prompt submitted while a tool call's hook is running, so the
  tool can't sweep inside its own call. It schedules the sweep on the pane's timer and returns at once with `Phone:
  reading the answers now. Those that pass are held with the pane's answers and sent about 30 s after the last answer
  (or at Send now, or at once when no ask is left waiting), arriving once this turn ends; the pane's Phone line says what came of them.` The counts, `Phone: N
  taken (KEYS), M refused (reasons)` or `Phone: nothing new`, appear in the coordinator pane's Phone status line, not
  in the tool result. Taken means accepted and held: each answer's outcome, Delivered or Refused with why, shows on
  the phone. With no pane open it refuses with `phone_answers: open the coordinator pane first (open_pane): its timer
  is what sweeps.`

## When answers arrive

The phone inbox works only in an interactive coordinator with the pane open. The sweep runs from the pane's timer
every 60 seconds, and `phone_answers` only speeds it up. In a background (`--bg`) session phone answers are not
picked up at all. A one-shot headless session has no Artifact tools. Only the session that holds the coordinator's
name takes answers. Another one with the pane open (the old coordinator in a handover's overlap, or `/coordinator` run
in a task session) leaves the rows for the coordinator's sweep, and its Phone line says `Phone: not taken here: …`. If the check itself fails, the line says the answers wait and
the next sweep tries again.
An answer that passes then goes the way a pane click does: it is held until 30 seconds pass with no other answer (or
the pane's Send now, or an answer to the last waiting ask) and arrives in one prompt with the clicks held with it. If by then another session holds the
name, it is refused `not delivered: …` and the ask stays in the pane. A busy coordinator gets that prompt when its
current turn ends. So an answer reaches the coordinator within about a minute and a half, plus the rest of a busy
turn.

## Pairing

1. In the coordinator pane's Phone section, press `Pair a phone`. That opens a pairing window of 10 minutes. The hub
   notes the requests it can already see, and never lists those; the pane lists a request only inside the window,
   and only one the hub saw first after the press (not by the phone's own clock). Outside a window the status line
   says `Pair a phone opens pairing for 10 minutes`.
2. On the phone, within those 10 minutes, tap "Pair this phone" (give it a name, default `Phone`). The phone makes a
   key that never leaves it and shows a code `XXXX-XXXX-XXXX-XXXX`. The phone shows a code only for a key it made in
   that visit, right after you tap Pair: a paired phone shows its code only in the visit it paired in, and says `This
   phone is paired` after that. A page reopened with an unfinished request asks you to Pair again, with a new key.
3. Within a minute the pane shows `Pair phone XXXX-XXXX-XXXX-XXXX ("<label>")? Pair only if your phone shows this
   code.` with Pair and Reject. The code comes first. The label is the phone's own word and is plain: only letters,
   digits, spaces, `-` and `'`, at most 24 characters. It shows as `Phone` when it is empty or could pass for a code:
   after the other characters are dropped, with `O` read as 0, `I` and `l` as 1 and `S` as 5, and the spaces, `-` and
   `'` taken out, it holds 8 hex characters in a row. Pair only if the codes match.
4. If two phones ask at once, each row has only Reject, under `Two phones asked to pair at once: reject them, then pair
   one phone at a time.` A Reject then closes the window and hides the other request, so press `Pair a phone` again,
   then close and reopen the phone page (it offers Pair again only then, or after its 10 minutes) and tap Pair.
5. A Pair closes the window. A request that is over 10 minutes old when you press Pair pairs nothing: the pane says
   `That pairing request is over 10 minutes old: tap Pair again on the phone.` A request not approved within 10
   minutes expires, and the phone offers Pair again. If you Reject, the phone offers Pair again with a new key.

Each paired phone has an Unpair button in the pane. An unpaired phone's answers are refused `unpaired device`, and the
page offers Pair again.

## What the phone shows

Per answer: `Sent — the coordinator picks it up within a minute`, `Queued`, `Delivered`, or `Refused: <reason>`. A
Recent answers list keeps the last 20. Refusal reasons: `malformed answer`, `unpaired device`, `bad signature`,
`expired` (answered more than an hour ago), `clock ahead` (the phone's clock is more than 5 minutes ahead),
`already used` (a replayed answer), `withdrawn or changed` (the ask was cancelled or answered elsewhere, something the
phone showed of it changed, its id now belongs to a later ask, or the phone no longer shows it: see "Limits"), `not an
option`, `already answered`, `answered since` (the ask's key was answered in this project after the phone signed this
answer, in the pane or by a phone answer signed later, so the older one isn't sent after it), `not delivered: <why>`,
`page changed`, `inbox off` (the inbox was turned off before the answer was read).

The phone's Delivered and Refused marks come from the page database, which any session can write. The pane's Phone line
and the coordinator's prompts are the record of what was delivered.

## Limits

- An ask that carries a comment body (a comment post) is not shown on the phone: its text and sha256 are read in the
  pane, so it is answered there.
- An ask whose action is over 2000 characters is not mirrored either: a long action is read in the pane, so it is
  answered there.
- Nor are OLD asks (queued over 24 hours ago), asks the status's Stale section flags, or settings asks (key
  `settings-ID8`, or a settings action). The pane marks the first two and the phone can't, and a settings ask's Yes is
  a grant that only a pane click writes. An answer the phone sent before its ask left the phone is refused `withdrawn
  or changed`.
- The sweep doesn't see an answer typed in the coordinator's chat, so answer a mirrored ask in the pane or on the
  phone, not in chat. When you do answer one in chat, the coordinator withdraws the ask
  ([relaying.md](../skills/orchestrating-sessions/relaying.md#answers)), so a phone answer to it is refused `withdrawn
  or changed`.
- A phone answer is timed by when it was signed, on the phone's clock. A phone clock that runs fast (by up to 5
  minutes: more is refused `clock ahead`) can let an answer tapped before a later pane answer to the same key through.
- `phone_setup ""` clears only its own project from the page. The URL is the account's, so the inbox goes off for
  every project, but another project's asks stay on the page until its coordinator calls `phone_setup ""` too.
- A sweep runs node for at most 10 rows; the rest wait for the next sweep, a minute later.
- The phone offers the listed options only. Answers in your own words stay in the terminal's question dialog.
- The mirror shows up to 50 of the oldest asks that fit the page's size limit. An ask too large to mirror is skipped
  and must be answered in the pane.
- Details and activity are cut at 4000 characters. An answer over 8 KiB isn't sent (the card says to answer in the
  terminal).

## Updating the page

After a plugin update the coordinator calls `phone_setup` first. If the published page is still the plugin's current
`inbox.html`, nothing more is needed. Only if it refuses does the coordinator republish `inbox.html` over the old
page (same URL) and call `phone_setup` again. A republish is a new version, so that call moves the pin: it waits for
the user's Move page press in the pane (the `phone_setup` bullet above), and then every phone pairs again (see "The
page check"). On one Android phone in the claude.ai app, the key was tested to survive an app restart and a
republish, and pairing and answering were tested end to end before phones had to pair again after a republish. Other
browsers and iOS are untested.

## The page check

The coordinator only uses the page that `phone_setup` accepted. `phone_setup` reads the published page back and
checks two things: its content is exactly the plugin's `inbox.html`, and its published version is the one
`phone_setup` accepted. Any later publish to that URL counts as a changed page until it is accepted (below), even an
identical republish. While the page counts as changed:

- answers are refused `page changed`;
- pairing requests are hidden, and a Pair press is refused;
- the pane's Phone line shows `The page at <url> isn't the plugin's inbox.html: republish it from the plugin
  (phone-inbox.md), then call phone_setup again.`

A new version or URL is accepted at the first setup, or, for a pin that moves, at the user's Move page press (the
`phone_setup` bullet above). It first refuses every answer still waiting, for every project, with `page changed`. Then
it rejects every phone key in the page database, whatever its state, and clears the paired list. Each phone then
shows Pair again and makes a new key, so a key that a changed page stored on the phone can't be paired later, and a
key paired through an old page isn't trusted on the new one. Pair each phone again as in "Pairing", starting with
`Pair a phone` in the pane. When a move can't clear the waiting answers, the pane's Phone line says `Couldn't clear
the phone's pending answers (<why>): call phone_setup again.`. When it can't list the phone keys, it says `Couldn't
reject the old phone keys (<why>): call phone_setup again.`. Nothing is stored with either text. With the second, the
waiting answers were already refused `page changed`.

If the page can't be read back during a sweep, waiting answers are left untouched and the Phone line shows `can't
check the phone page: <why>`.

After a page change, close the phone page and open it again. Code loaded while the page was different keeps running
in an open tab even after the page is fixed and accepted again.

## What the signature protects

- A coding session that can write the page database (any session can call `ArtifactData`) can't forge an answer:
  rows without a paired device's valid signature are refused `bad signature` or `unpaired device`. A replayed answer
  is refused `already used`. An answer is bound to the ask's id, key, question and queue time, to everything the phone
  drew of it, and to the listed option.
- Pairing is the trust step: only your Pair press in the pane trusts a device, and only if the codes match. A session
  that can write the page database can still add a request; "Pairing" says how the pane limits that.
- Page integrity: `phone_setup` and every sweep with answers to handle check the published page (see "The page
  check"). If a session republished the page with other code (which could make the phone sign things while the page
  is open), its answers are refused `page changed`, new pairing is blocked and the pane warns. A key that a changed
  page stored on the phone is rejected when the page is accepted again.
- The key's home: the phone keeps its key in the page's own browser storage (IndexedDB `phone-inbox`). Each
  claude.ai artifact runs at its own origin, so no other artifact, yours or anyone's, can read or use that key. This
  was checked on 2026-12-02 in the Android claude.ai app: two artifacts had different origins, and neither could see
  the other's IndexedDB or the inbox page's. Other apps and browsers weren't checked.

It does not protect against:

- A session that deliberately edits the plugin's store file (a plain JSON file in `plugins/store/` under the account's
  config dir) to add its own device. The transcript-based approval gate has the same limit.
- Anyone who holds the unlocked phone.
- A phone page tab that is already open when the page is changed: it keeps running the code it loaded until it is
  closed and opened again.

One residual case: if the coordinator stops between marking an answer `Queued` and submitting it, the answer stays
`Queued`. The ask is still waiting in the pane, so answer it there.
