---
name: refactor-pass
description: Run a maintenance/refactor analysis pass and optionally execute safe write-mode fix commands.
argument-hint: "[--target <repo>] [--write]"
allowed-tools: Bash, Read, AskUserQuestion
---

Run:

```bash
scripts/refactor-pass.sh $ARGUMENTS
```

Default mode is report-only.
