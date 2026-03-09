---
name: docs-list
description: List docs with summary/read_when metadata and warnings for missing frontmatter.
argument-hint: "[--target <repo>] [--strictness warning|error|off]"
allowed-tools: Bash, Read, AskUserQuestion
---

Run:

```bash
scripts/docs-list.sh $ARGUMENTS
```

Dry behavior only (no repo mutation).
