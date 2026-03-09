---
name: sync-just-talk-to-it
description: Sync previously installed Just Talk To It managed items in a target repository. Runs dry-run by default and only writes when --write is provided.
argument-hint: "<target-path> [--write]"
allowed-tools: Bash, Read, AskUserQuestion
---

Sync managed workflow files in a target repository.

## Steps

1. Parse arguments:
   - Required target path
   - Optional `--write`

2. Run dry-run first:

```bash
scripts/sync.sh --target <target-path>
```

3. If `--write` was passed, run sync:

```bash
scripts/sync.sh --target <target-path> --write
```

4. Report:
   - Target path
   - Summary counts (planned/changed/skipped/conflicts/errors)
   - Report path and manifest path (if write mode)
   - Conflicts that require manual merge

If the manifest is missing, instruct the user to run `/apply-just-talk-to-it` first.
