---
paths:
  - "plugins/**/*.md"
  - "**/SKILL.md"
  - "CLAUDE.md"
  - "CLAUDE*.md"
  - "AGENTS.md"
  - "LANDING.md"
  - ".claude/rules/*.md"
  - "plugins/**/reply-card.txt"
  - "plugins/**/session-brief.jq"
---

# Writing an instruction

The trigger decides whether it is followed: a script or hook beats a line, a line beats a pointer. Each always-on
line (CLAUDE.md or its AGENTS.md, the reply card) carries its action itself; the linked doc keeps the details. Which layer an
instruction goes in: "Where an instruction goes" in `plugins/session-orchestration/writing-instructions.md`.
