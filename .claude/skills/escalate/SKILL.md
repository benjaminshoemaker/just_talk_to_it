---
name: escalate
description: Build a structured escalation bundle with redaction and optional backend handoff.
argument-hint: "--target <repo> --title \"...\" --problem \"...\" [--constraint \"...\"] [--attempt \"...\"] [--file <path>] [--glob <pattern>] [--backend bundle|codex|oracle] [--write] [--run-backend]"
allowed-tools: Bash, Read, AskUserQuestion
---

Run:

```bash
scripts/escalate.sh $ARGUMENTS
```

Default is dry-run; use `--write` to create the bundle.
