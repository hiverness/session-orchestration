---
paths:
  - "**/*.test.sh"
  - "**/orchestrating-sessions/**"
  - "**/session-orchestration/lib.sh"
  - "**/session-init"
  - "**/session-status-adapter"
---

# Running session-status.test.sh

In `session-status.test.sh` run only the sections your change touches: `bash session-status.test.sh NAME…`, picking
each `if section NAME; then` block that runs the option or behaviour you changed
(`grep -n -e '--yourflag' -e '^if section'` shows which; a fixture or helper change at the top touches all of them).
