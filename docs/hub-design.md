# Multi-agent hub: design

## What it is

One system for Claude Code agents that do code work across people and machines: tickets, then pull requests, then
review, then merge. Some agents run in parallel on one machine. Some belong to other people and run on their
machines. Humans answer the agents' questions when they get to them. The system can change an agent's model, effort
and permission mode.

This plugin's coordinator is the single-machine base, and it already runs that part today. A coordinator session
starts `claude --bg` workers and tracks them from their logs. Async questions appear as buttons in a terminal panel.
A merge waits behind a verified approval.

Two pieces sit on top of it:
- a **department lead** on each person's machine: that person's coordinator, under that person's own Claude account;
- a **hub server**, always on, that a group of people steer through a web dashboard.

The hub is a program, not a Claude session. It routes tasks and questions, keeps the queues and timeouts, and records
who answered. An always-on coordinator on the server would resend its whole context on every wake, need handovers as
that context grows, and run with nobody watching it. A model is called only for a judgement, and only if Phase 5 is
built.

The work is code in git repos. Leads and workers run on WSL Ubuntu, macOS or Linux.

## Status

| Piece | Where | State |
|---|---|---|
| Live model, effort and mode changes | [features/agent-settings.md](../plugins/session-orchestration/features/agent-settings.md) | built |
| Phone inbox, a private claude.ai page | [features/phone-inbox.md](../plugins/session-orchestration/features/phone-inbox.md), behind `features.phone_inbox` | built |
| One signed approval record for every answer source | this document | not built |
| Hub server (Phase 3) | its own repo, `hiverness/congregation`, empty so far | not built |
| Departments on the hub (Phase 4) | this document; behind `features.hub` | not built |
| Judgement on the hub (Phase 5) | this document | decided once Phases 3 and 4 are in use |

Each optional piece is a `features.*` key, off by default. Its features doc has a Start line and is read only when
the key is on.

## Architecture

```
Hub server (always on; its own repo)
  hub (Node 22 + SQLite, user "hub"): routing, queues, timeouts, first answer wins, audit log
  hub <--HTTPS (Cloudflare Tunnel)-- group dashboard (GitHub login; phone-first)
  hub <--HTTPS, per-dept bearer token, outbound polling-- department leads

Each person's machine (WSL / macOS / Linux)
  department lead (this plugin's coordinator) -> parallel `claude --bg` workers (one per ticket -> PR)
  the hub is one more Links transport, beside the GitHub-repo one
  human <-> terminal panel  +  private claude.ai page (answers signed by a paired phone)
```

- A department lead talks to its own human through the terminal panel and the phone inbox.
- A department connects out to the hub over HTTPS with a per-department token, and polls. Nothing connects in.
- The hub is a web app plus SQLite, run as its own Unix user, so nothing else on the server can write its database
  or read its signing key.
- The hub aims each question at a person, a department or "anyone". The first allowed answer wins, and everyone sees
  who answered.
- Text from other departments, the group or PR text is wrapped as data, as Links do it. Control requests are fixed
  fields that a script applies, not free text that a model acts on. `hub.*` and `policy.*` are personal-only config
  keys, so a repo file someone commits can't redirect or loosen them.

## Changing a session's model, effort and mode

`session-status --set` has three tiers. The rules for each are in
[features/agent-settings.md](../plugins/session-orchestration/features/agent-settings.md). In short:

1. **Live** (model and effort). The `turn.step` hook in the hooks module (`register.tsx`) rewrites `model` and
   `effort` on each request from an override file, so the change applies mid-turn. The engine's own types describe
   this rewrite and say it lasts one step.
2. **Resume** (permission mode, or when live isn't possible). `set.sh` runs `claude --bg --resume ID` with the new
   `--model`, `--effort` and `--permission-mode`. That starts a copy under a new id, holding the whole conversation.
   The copy is tracked as the successor of the old session, through `supersedes()`, the way `--handover` tracks one.
3. **Fresh**: `--handover`, for when the context is too big for a resume.

**Who may change what.** A department's own `policy.*` keys say what its lead may set without asking. Outside them,
and for `plan` and `bypassPermissions` always, the change goes on the pane as an `ask_approval` naming the action
and the session. The user's Yes writes a grant, and `set.sh` takes that grant, however `--set` was called. See
[relaying.md, Grants](../plugins/session-orchestration/skills/orchestrating-sessions/relaying.md#grants). There
is no way for a caller to claim to be the user.

**Cost.** A model switch discards the prompt cache. The next request writes the whole context again at the new
model's cache-write price. A step down for a short wait, such as waiting on CI, can therefore cost more than it
saves. [choosing-model-effort, Stepping down](../plugins/session-orchestration/skills/choosing-model-effort/SKILL.md#stepping-down)
says when a step down pays. Each switch is logged with the context size it applied to.

## Answer sources

An approval is a Yes from the user. Today it comes from one of these places, all tied to the user's own machine.

1. **The pane click.** A click on an option starting "Yes" writes a grant, as
   [relaying.md](../plugins/session-orchestration/skills/orchestrating-sessions/relaying.md#grants) describes.
2. **A phone tap.** The paired phone signs the answer. Once the signature checks out, the coordinator submits the
   same answer text as a click ([asking.md](../plugins/session-orchestration/skills/orchestrating-sessions/asking.md)).
   It writes no grant, so a Yes from the phone goes the relay way. See
   [features/phone-inbox.md](../plugins/session-orchestration/features/phone-inbox.md).
3. **A click in the coordinator app** (`hivemind`), for a session the app hosts. The approval hook asks instead of
   denying, and Approve in the app's Inbox answers that one call: no grant, no relay. The app logs each answer in its
   `decisions.jsonl` with the sha256 of the call's input. See
   [app.md](../plugins/session-orchestration/interfaces/app.md#permission-prompts-and-trust).
4. **A yes in the session itself**: typed in chat, given in the question box
   ([asking.md](../plugins/session-orchestration/skills/orchestrating-sessions/asking.md)), or a click in the
   terminal's own permission dialog, where the approval hook asks in a session someone is attending.

**The phone's trust store.** The paired phone's public key lives in the plugin's store file, a plain JSON file under
`~/.claude/plugins/store/`. The coordinator guard refuses tool writes to that file, as it does for grants. The guard
is a text check, so code that builds the path gets past it, as it does for grants. The store is protected against
the model's tool calls, not against code that runs as the user.

### One approval record

The approval hooks match text today: the answer line, the relay block, the words of an Action. Matching text has
refused correct approvals, such as a comment post refused as a review's because the session's name held the word
"review" (issue #263). Hub answers arriving as prompt text with a prefix to match would extend that to approvals
from other people.

So every source whose answer a hook checks makes the same record, and the hooks check the record instead of text:
- **Fields.** The action, the sha256 of the exact content it approves (a body file, a diff), the session, an expiry,
  the signing key's id, and a signature over all of them.
- **One verifier** in the approval hooks for every source. The pane, the phone and the hub differ only in whose key
  signed.
- **The pane** signs with a key the hooks module holds. That key sits under the same user as the model, so for the
  pane this is one format and one verifier, not extra security: it is protected as grants are today.
- **The phone** signs with its paired key, as it does now. Its answer becomes a record instead of answer text.
- **The app** adds the record's missing fields (the expiry, the key id and the signature) to its `decisions.jsonl` line.
  There it is an audit record only: the click answers the waiting call after the hook has run, so no hook checks it.
  The terminal's permission dialog answers the same way and leaves no record.
- **The hub** signs with its own key, which the department pinned at enrollment.

The plugin builds the record first, for the pane and the phone, as a change of its own before Phase 4 (the app's side
is hivemind's change, on the same schema); it fixes the local pane by the same work. From Phase 3 the hub repo's
published schema carries the same format.

**Hub answers are a new kind of approver.** Today approvals never cross machines: only a machine's own user, on its
pane or paired phone, in the app or in the session, can answer for it. A hub answer comes from any allowlisted
login. So a hub answer approves only what happens on the hub, such as who takes a task or which answer wins. A
department's own actions (a merge, a post, a mode change) still need its own user's Yes. Before a hub answer may
approve anything on a machine, the approval docs must say:
- who counts as the user for that approval;
- what a hub answer may approve;
- how the hub key is rotated or revoked.

## The hub server (Phase 3)

The hub lives in its own repo, `hiverness/congregation`, not in this one. It is a different runtime
with its own CI and releases: a deploy, not a plugin version. It has a public surface with OAuth and secrets. This
repo's CI, scrub, docs-lint and releases are built around `plugins/`, which the marketplace ships to every user.

- **What stays here.** The client: the plugin, the hub's Links transport and the approval verifier.
- **The contract.** The hub repo owns the API: `/api/v1`, the message kinds, the size caps and the signed record's
  format. It exports them as JSON Schema from its zod types, with fixture messages and signatures. The plugin pins an
  API version and tests its client against the fixtures, so neither repo's CI needs the other running.
- **Deployment.** A group's real deployment (domain, tunnel credentials, login allowlist, backups) stays private to
  that group, in neither repo.

Phase 3 is the minimum: messages, questions and the audit log.

- **Stack.** Node 22 TypeScript, run by type-stripping, so there is no build step. `fastify`, `@fastify/cookie`,
  `better-sqlite3` and `zod`. Pages are server-rendered with escaped templates, updates use SSE, and the dashboard
  installs on a phone as a PWA. A `hubctl` command manages people, departments and tokens.
- **Tables.** `people(login, role)`, `departments` (owner, token hash, last seen, status), `dept_members`, `messages`
  (a sequence number, department, direction, kind `task|result|ask|answer|note|status`, a body of at most 8 KB),
  `questions` (target a person, a department or anyone; options; state; timeout; who answered; the signed record),
  `audit`, `web_sessions`.
- **First answer wins.** One `UPDATE questions … WHERE id=? AND state='open'`, then a check that exactly one row
  changed. The winning answer is a record the hub signs.
- **API.** Humans use a cookie and a CSRF token. Departments use `GET /api/v1/dept/inbox?after=SEQ` and
  `POST /api/v1/dept/{messages,ack}`. `GET /api/v1/pubkey` serves the signing key. Rate limits and size caps apply
  throughout.
- **Login.** GitHub OAuth with the `state` check, against an allowlist of logins mapped to roles and departments.
- **Exposure.** Cloudflare Tunnel by default: it needs no inbound ports and can add Cloudflare Access. Caddy is the
  alternative for a box with a public IP.
- **Dashboard.** Departments and their status, tasks, questions with who answered, and the audit log.
- **Tests.** `node:test` in the hub repo's CI: two answers racing give one winner; department, person and anyone
  permissions, with a viewer refused; department A can't read department B; CSRF, OAuth `state` and size caps; the
  hub's records verify and match the published fixtures; every write makes an audit row.
- **Done when** someone answers on a phone, everyone sees "answered by @x", and the answer is in the audit log.

## Departments on the hub (Phase 4)

The hub is one more transport for
[Links](../plugins/session-orchestration/features/remote.md#links-another-accounts-coordinator-or-another-persons),
not a second messaging feature. It takes the shape of `interfaces/` (issue #257): the core docs name Links' verbs
(`--link send`, `--link fetch`, `--link list` and the rest) and never a transport, and each transport has its own doc
saying how the verbs are done over it, the way each host has its doc under `interfaces/`. The GitHub-repo transport's
text moves into its own doc, and the hub's doc sits beside it. The core docs then don't need to know about the hub.

- The `task` and `result` kinds, which Links lists as not built, are built once and work over both transports.
- There is one send gate, with the 8 KB cap, `link_scrub`, the data wrapping of incoming text, and the
  approved-action hook's link gate. All of them are Links' own, and the hub transport passes through them. A fix to
  one gate then can't miss a second one.
- A department enrolls with the hub URL and its token. The token is read from stdin and stored at mode 0600. The
  hub's public key is pinned after the user's Yes on the pane.
- The watcher polls the hub where it polls Links now, and incoming messages land in the coordinator inbox as data.
  A task is a proposal unless the link's `--accept work` says otherwise, as for any link.
- A control request from the hub (model, effort, mode) goes through `policy.*`, then `--set`. Anything outside policy
  becomes a pane ask. `bypassPermissions` is never accepted from a remote request. The hub gains its controls on the
  dashboard and a `control_requests` table for them.
- A `status` message is built from structured fields only and goes without a click. Every other kind needs the
  user's Yes, as a link send does.

**Done when** a dashboard task reaches the department within about 2 minutes, the user accepts it on the pane, a
worker opens a PR, and the result shows on the dashboard. A `sonnet`/`low` control applies live, and a
`bypassPermissions` control is refused.

## Judgement on the hub (Phase 5, decided later)

Phase 4 already gives the value: a dashboard task reaches a department, its person accepts it on the pane, and a PR
comes back, with no lead on the server. Whether Phase 5 is built is decided after people use Phases 3 and 4. If it
is, the hub calls a model once per judgement: splitting a ticket, picking an owner, writing a summary. The model gets
structured input and returns a proposal, which goes to a person or a department like any other task or question.
Routing, queues and timeouts stay in the hub's own code.

## Order

1. The signed approval record, in this repo.
2. Phase 3, in the hub's repo.
3. Phase 4, in this repo: the hub transport and `features.hub`.
4. Phase 5, if use shows the need.

## Risks and open decisions

- **Who pays for the hub's model calls**, if Phase 5 is built. One call per judgement costs far less than an
  always-on session, but it still needs an account, probably with API billing rather than a personal login. The group
  decides before Phase 5.
- **Whether the hub's dashboard starts from hivemind's page**, which already shows roles, asks and answers for one
  person on one machine, or is written new. Decide before Phase 3 starts.
- **What a yes typed in chat or given in the question box becomes** once the hooks check records: no key signs it.
  Until that is decided, its text check stays.
- **The hooks-module API still changes.** The plugin checks for a feature at runtime and falls back to the resume
  tier. `--init --check` can check the Claude Code version.
- **Cloudflare sees dashboard traffic.** Use Caddy if that is not acceptable.
- **Prompt injection** through other departments, the group or PR text. Incoming text is wrapped as data, as
  [Links](../plugins/session-orchestration/features/remote.md#links-another-accounts-coordinator-or-another-persons)
  do it. Controls are applied by a script, tasks need the user's Yes, and approvals are signed records (see Answer
  sources).

## Later

- `--init --check` gains the WSL checks (the Linux `claude` and `python3` ahead of the Windows ones on PATH, the
  needed tools installed), in a separate plugin PR.
- `features.hub` and its `features/hub.md`, with a Start line, arrive with Phase 4, alongside the hub transport.
- Notifications from the hub: Web Push or a self-hosted ntfy, sending a count and a link only.
