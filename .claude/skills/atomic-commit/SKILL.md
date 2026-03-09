---
name: atomic-commit
description: Create a path-scoped atomic commit for explicitly listed files.
argument-hint: "--message \"...\" --path <file> [--path <file> ...] [--repo <repo>] [--dry-run] [--no-commit]"
allowed-tools: Bash, Read, AskUserQuestion
---

Run:

```bash
scripts/atomic-commit.sh $ARGUMENTS
```

Use `--dry-run` first for safety.
