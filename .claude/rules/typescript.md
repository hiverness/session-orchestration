---
paths:
  - "**/*.ts"
  - "**/tsconfig.json"
---

# Type-checking a plugin

`tsc -p plugins/<plugin>` needs the engine's generated `.claude-plugin/types/`, which is untracked: copy it from the
main checkout into a new worktree first, or tsc finds no tsconfig and writes stray `.js` next to the sources.
