---
name: apply-just-talk-to-it
description: Apply the Just Talk To It workflow pack to a target repository. Runs dry-run by default and only writes when --write is provided.
argument-hint: "<target-path> [--mode new|augment] [--write]"
allowed-tools: Bash, Read, AskUserQuestion
---

Apply this toolkit to a target repository with safe defaults.

## Steps

1. Parse arguments:
   - Required target path
   - Optional `--mode` (`new` or `augment`, default `augment`)
   - Optional `--write`

2. Run dry-run first:

```bash
scripts/apply.sh --target <target-path> --mode <mode>
```

3. If `--write` was passed, run apply:

```bash
scripts/apply.sh --target <target-path> --mode <mode> --write
```

4. Report:
   - Target path
   - Mode
   - Summary counts (planned/changed/skipped/conflicts/errors)
   - Report path and manifest path (if write mode)

If target path is missing, ask user for it before running commands.
