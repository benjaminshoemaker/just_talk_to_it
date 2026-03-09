---
name: propagate-pattern
description: Create cross-repo propagation plans for fixed-string replacements and optionally apply them with safeguards.
argument-hint: "--search-text \"old\" --replace-text \"new\" [--search-root <path>] [--max-depth N] [--file-glob <pattern>] [--repo-pattern <text>] [--write] [--include-dirty]"
allowed-tools: Bash, Read, AskUserQuestion
---

Run:

```bash
scripts/propagate-pattern.sh $ARGUMENTS
```

Default behavior is patch-plan only.
