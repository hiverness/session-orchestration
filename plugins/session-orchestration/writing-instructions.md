# Writing instructions

The plugin's skills, feature docs and the reply card are prompts: Claude follows them. Write them by Anthropic's
prompting guides, Agent Skills pages and the pages listed below.

Last reviewed 2026-12-23 against: blog/unhobbling-agent-harnesses, prompt-engineering/overview,
prompt-engineering/claude-prompting-best-practices, agent-skills/overview, agent-skills/quickstart,
agent-skills/best-practices, agent-skills/enterprise, agent-skills/claude-api-skill,
strengthen-guardrails/mitigate-jailbreaks, strengthen-guardrails/reduce-hallucinations,
strengthen-guardrails/increase-consistency, strengthen-guardrails/reduce-latency,
strengthen-guardrails/reduce-prompt-leak, strengthen-guardrails/handle-streaming-refusals, cc/memory,
cc/best-practices, cc/skills, cc/sub-agents, cc/hooks-guide, cc/context-window, cc/cross-session-messaging,
cc/large-codebases, cc/agent-teams, cc/workflows, cc/goal, cc/plugins/components,
prompt-engineering/prompting-claude-fable-5-2, prompt-engineering/prompting-claude-opus-5-6,
prompt-engineering/prompting-claude-sonnet-5-6, prompt-engineering/prompting-claude-haiku-5-5,
blog/the-new-rules-of-context-engineering-for-claude-5-generation-models, blog/rethinking-claude-code-best-practices,
blog/getting-the-most-out-of-opus-5-5, blog/getting-the-most-out-of-opus-5-6, blog/building-with-claude-sonnet-5-5,
blog/which-claude-model-should-you-build-with, blog/spending-your-effort, blog/what-a-task-costs-on-opus-5-5,
blog/lessons-from-building-claude-code-how-we-use-skills,
blog/lessons-from-building-claude-code-prompt-caching-is-everything, blog/seeing-like-an-agent,
blog/a-harness-for-every-task-dynamic-workflows-in-claude-code, blog/how-the-claude-code-team-thinks-about-verification,
blog/using-claude-code-the-unreasonable-effectiveness-of-html, blog/building-effective-agent-automations,
blog/automating-eval-design-and-hillclimbing, blog/chaos-loop-claude-docs-launch, blog/claude-code-in-the-cloud,
blog/getting-started-with-claude-code-mods, blog/how-we-made-claude-ai-faster, blog/our-prs-doubled-every-45-days,
blog/safely-scaling-multi-agent-teams-with-fable-5-2, blog/solving-code-review-at-anthropic,
blog/the-work-after-you-open-a-pr.

Skipped, older models' pages: prompt-engineering/prompting-claude-fable-5,
prompt-engineering/prompting-claude-fable-5-1, prompt-engineering/prompting-claude-opus-4-8,
prompt-engineering/prompting-claude-opus-5, prompt-engineering/prompting-claude-opus-5-5,
prompt-engineering/prompting-claude-sonnet-5, prompt-engineering/prompting-claude-sonnet-5-5.

Of the per-model prompting pages (`prompt-engineering/prompting-claude-*`), only the current models' are reviewed;
an older model's page goes on the line of skipped pages above. A new model's page is reviewed like any other page,
and that review moves the page of the model it supersedes to the skipped line. The coordinator of the plugin repo's
project sees a `docs watch:` Notices line for every watched page neither list has
([features/docs-watch.md](features/docs-watch.md)).

To act on one: read the page (a platform page's URL plus `.md` gives its Markdown), change the skills and docs
where it changes how they should be written, then add the page to the list, with a period only at its end, and
update the date.

## Where an instruction goes

The trigger decides whether an instruction is followed, not its wording: in the plugin repo's own sessions (14 days, 2026-11), a script doing the step or a brief
naming it held 93–100% of the time, an always-on line carrying its action 89%, a bare "read X when Y" pointer 40–59%.
Put each instruction in the first layer that fits:

| Layer | What goes there | Not there |
|---|---|---|
| Hook | A rule that must always hold and a script can check (approvals, the question box); its text is the denial message, plus one always-on line | Advice, procedure |
| Script | A deterministic step or lookup (kind → model and effort, status, checks) | Judgement |
| First prompt or brief | What this task reads first; its one-off decisions | Standing rules |
| Always-on line (CLAUDE.md, the reply card) | A requirement a model can't infer, one line carrying the common-case action itself, then "details: X" | Overviews, procedure, a rule for one file type |
| Path-scoped rule (`.claude/rules/*.md` with `paths:`; repo only, a plugin can't ship one) | A rule that matters only when touching matching files | What a session needs before it opens a file |
| Skill | A named, multi-step workflow a name starts (a slash command, a first prompt, a session kind) | A procedure inside another workflow; reference |
| Linked doc, read whole for its situation | One situation's procedure and edge cases; reference with a contents list | What the pointer line already carries |
| Project memory | Decisions and incidents, until they graduate into a layer above | Rules a doc already has |
| MCP tool schema | What the tool does and its parameters | The protocol (the card has it) |

- **Skill or plain .md**: a skill only when a name starts it; everything reached from a read-when table, a skill,
  the card or CLAUDE.md is plain .md, free until read, while a skill's description costs tokens on every request.
- **Never rely on a description alone for a mid-task trigger**: back it with a one-line always-on cue, as the reply
  card does for friction.

## From the per-model pages

Take a page's finding, not its sample text: those texts are for apps that build their own prompts, and one can cost
more than it fixes (Opus 5.6's text against check-ins also made it follow some instructions less), so add one only
where a session shows the behavior (Opus 5.6, Sonnet 5.6). A rule citing a skipped model's page stays until a
current page contradicts it or the current models no longer show the behavior.

- **"Never" reads as absolute** (Fable 5.2). Write it only where no exception exists; otherwise "ask before X",
  with the scope and the reason.
- **Approval rules name the exact actions that need a yes**, and the routine steps that don't (Fable 5.2,
  Approvals: a broad "sending messages to people" rule made it hold back routine requests).
- **Asking a session to go on names what to do next**, never a bare "continue" or "go on" (Fable 5.2, Approvals;
  Opus 5.5, unattended runs: name the open items). When the same failure comes back, don't nudge a third time:
  escalate (the coordinator's "same failure twice").
- **Name the early stops to avoid and the ones wanted** (Opus 5.5, Fable 5.2, Sonnet 5.5, Haiku 5.5; Opus 5.6 can
  pause over a minor side effect, Sonnet 5.6 over a question it could settle; Safely scaling multi-agent teams:
  helpers judged 47 of 60 statements infeasible, and the team proved most; How we made claude.ai faster: threads
  slowed once a target was met). The worker's "keep working" paragraph, the reply card and the brief's "Keep working
  until done or blocked" do this: keep them. Going on has its own edge: an unclear detail is settled and named in
  the report, a change or message outside the task is suggested, not made (Sonnet 5.6).
- **A caution says what to do about it** (Opus 5.6 can take a note, another agent's warning or its own earlier plan
  as a rule and leave the work unfinished, and can stop when another agent objects, even wrongly): in a brief, a
  memory entry or a message, write "check X, then go on" or "ask before X", not only "X is risky". A rule that must
  hold goes in a hook or an always-on line, not in a message one session passes to another (Getting the most out of
  Opus 5.6). Leave out that post's own line against trusting other bots: here a coordinator's message can carry the
  user's approval.
- **No instructions to think more or less, or to write reasoning into a reply** (Opus 5.6, Sonnet 5.6, Fable 5.2):
  effort is the control, and asking for written-out reasoning can be refused. Sonnet 5.6 does follow a "minimal
  thinking" line, but it is meant for fast chat: replies get less thorough and strict formats slip, so lower the
  kind's effort instead. The one exception is narrow: an ask for a bare number says to work it out first, with a
  tool or a script (Opus 5.6 at low and medium effort can skip steps and miscalculate).
- **No standing instruction to delegate to subagents** (Fable 5.2). A single review at a named point is fine: a fresh
  subagent that saw none of the work checks the result (worker.md's blind acceptance check; Getting the most out of
  Opus 5.6 advises it for anything people will see).
- **No hard sentence-style limits** such as "one instruction per sentence, at most 20 words" (Fable 5.2: they make
  the prose choppy), nor lines that drop grammar for brevity (Opus 5.6 writes more readably without them). A format
  rule says where it applies: Sonnet 5.6 follows one so closely that "minimize Markdown" all but ended its lists.
- **Reports are for a reader who saw none of the work**: what the reader must act on first, then key points in
  plain words, no term made up along the way (Fable 5.2; Opus 5.5 blog); a done gives each check's proof, or says
  which check is partial or missing and why (Sonnet 5.6 checks its work less at low effort), and names what failed,
  was assumed, or wasn't read or tested (Sonnet 5.6 can leave these out). In the reply card's status report the
  state comes first and the `Done:` line answers the brief's checks by number (worker.md's "Answer each check by
  number").
- **A length limit goes on the summary, not on the full record** (Opus 5.6 writes tighter than 5.5 and can drop
  points a reader needs): the status report is at most 5 lines, a report page it names runs as long as the material
  needs (the replies file, which every successor reads, keeps worker.md's cap). A limit that must hold is checked by
  a script, or asks for about 70% of it, since Opus 5.6 goes slightly over.
- **Text the harness adds after a tool result is occasional and opens by saying what it is** (Sonnet 5.5: frequent
  text there reads as an injection; Haiku 5.5 can ignore a user's words placed there; Opus 5.6 can ignore a decision
  or a handoff note with no introductory line, says the mid-conversation-system-messages page its guide links); the
  same reminder repeated every few turns made newer models hold to a stale plan instead of changing course (Seeing
  like an agent), and a goal stated once held across compactions (Chaos loop). The context watch adds it once per
  mark, the reply card once per session; the host's "hook additional context:" label opens both.
- **Effort levels don't carry over to a new model** (all four pages): measure `plan.models` again per model with
  retro's `kinds` report rather than copying the settings.
- **Context marks don't carry over to a new model**: measure them again with `retro.py marks` before copying
  `handoff.at`; the growth per request, the successor's re-read and the cache prices move the optimum.
- **A research instruction says what settles the question and caps the reading** (Opus 5.6 can read more than the
  task needs; Sonnet 5.6 can search until its context runs out, or give up early on a hard answer): cap searches and
  reads, not time, since a time limit also makes it stop early, and have the report name what stayed open. The
  research skill's caps and "Not checked" do this. Given several sources, also ask where they disagree: the answer
  shows faults in the sources, and whether they were read (Getting the most out of Opus 5.6).
- **A handoff or progress note lists the outside actions already done, each with its result** (a PR number, a SHA, a
  comment's URL), **and names files by full path** (Sonnet 5.6 can repeat an action after its context is reset, and
  loses paths in a compaction).

## From Unhobbling agent harnesses

- **Cut what a hook, script or tool schema already enforces**: its denial or schema carries the rule when it
  matters, so an always-on line repeating it costs every request (the reply card dropped its renderer, routing and
  start-no-session lines for this).
- **Cut rules for gaps the model no longer has, and give each kept rule its reason in a clause**, so the model can
  weigh it against an exception.
- **No booster bold, capitals or "be extra careful" lines**: IMPORTANT, MUST or NEVER in capitals makes the
  model apply the rule too widely (Rethinking best practices), so write the rule as a plain
  sentence with its reason; effort is the control; bold is for a run-in label.

## From the Claude 5 blog posts

- **Say the goal, the constraints, what done is and the check that proves it, not each step** (Skills, Rethinking
  best practices; the cloud sessions guide: a self-contained ticket says what's wrong, what done looks like and how
  to prove it; Chaos loop: ask for the outcome): a mandatory step list, a scratchpad rule or a verify-twice rule made
  Opus 5.5 write more and repeat tool calls (What a task costs on Opus 5.5), and an eval hillclimb cut such rituals
  first (Automating eval design). A procedure whose order matters goes in a script, or stays the numbered steps of
  the skill or linked doc that owns it (the table above), never in a brief or an always-on line.
- **An instruction to test or review says how much**: which checks, how often, and which work gets more (Opus 5.6
  checks its work more than 5.5 did and waits for each check, so some tasks take longer: Getting the most out of Opus
  5.6). "Run the one section that covers your change, once" does this, "test it thoroughly" doesn't. Leave a bug that is hard
  to reproduce or a risky change, such as a migration, as many checks as it needs, and give a review loop a number of
  rounds. The limit goes in the project's CLAUDE.md; a brief names only what differs.
- **Write only what a session can't see or infer**: no folder tours, no restating default behavior; the
  gotchas are the highest-signal lines (Context engineering for Claude 5, Skills).
- **No two layers that contradict**: a skill saying one thing and CLAUDE.md another makes the model weigh both
  on every request (Context engineering for Claude 5; Automating eval design cut contradictory rules first).
- **Shape the interface, not examples**: an enum and one rule in a tool schema guide better than worked
  examples, which narrow what the model tries, and structured output comes from a schema, not a format
  instruction (Context engineering for Claude 5, Seeing like an agent). A rule written from an incident names the
  behavior to change, not the incident's text: worked examples raised a score on the cases they came from and not on
  held-out ones (Automating eval design).
- **Always-on text and tool schemas stay fixed within a session; a changing fact goes in a message**: a hook's
  added context, not CLAUDE.md or a schema, since those are the cached prefix and a change re-bills it
  (Prompt caching is everything).
- **Write for the most literal model that reads it**: the plugin's docs are read by sessions on several models
  (`plan.models`), so precision is set by the smallest (Which Claude model should you build with).
