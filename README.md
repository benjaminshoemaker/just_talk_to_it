# just_talk_to_it

Conversation-first AI coding workflow toolkit.

## Goal

Ship quickly with AI agents while keeping complexity low:
- Prefer direct conversation over heavy orchestration.
- Add only high-leverage guardrails.
- Keep workflows portable across projects.

## Initial Scope

- Conversation-first prompting patterns
- Blast-radius and commit hygiene rules
- Lightweight docs indexing for agent context
- Optional escalation path to stronger models

## Apply to a Target Repo

Dry-run (default):

```bash
scripts/apply.sh --target ~/Projects/my-repo --mode augment
```

Apply changes:

```bash
scripts/apply.sh --target ~/Projects/my-repo --mode augment --write
```

Sync an already-installed repo after this toolkit changes:

```bash
scripts/sync.sh --target ~/Projects/my-repo
scripts/sync.sh --target ~/Projects/my-repo --write
```

Run automated smoke/regression checks:

```bash
scripts/test.sh
```

Bootstrap a new repo:

```bash
scripts/bootstrap-target.sh ~/Projects/my-new-repo --write
```

`apply.sh` currently manages two items:

1. `docs/just-talk-to-it-workflow.md`
2. Marker-based block insertion/update in `AGENTS.md`

`sync.sh` updates those same managed items only when local hashes still match the
last installed state. Locally modified managed files are reported and skipped.

## Slash Commands (Claude Skills)

This repo includes command wrappers as skills:

- `/apply-just-talk-to-it <target-path> [--mode new|augment] [--write]`
- `/sync-just-talk-to-it <target-path> [--write]`

Skills are located under `.claude/skills/`.

## Versioning and Releases

- Changelog: `CHANGELOG.md`
- Release process: `docs/releasing.md`

## Next

1. Define the core command surface.
2. Add reusable installer/sync commands for target repos.
3. Document migration path from spec-heavy workflows.
