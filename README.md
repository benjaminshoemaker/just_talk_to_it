# just_talk_to_it

Conversation-first AI coding workflow toolkit.

## Goal

Ship faster with AI agents while keeping complexity low and behavior safe.

## Principles

- Prefer direct conversation over heavy orchestration.
- Keep edits small, reversible, and verifiable.
- Preserve existing repo behavior; augment instead of rewriting.
- Escalate hard problems with structured context, not retries alone.

## Install + Sync (v0.1 core)

Dry-run install into an existing repo:

```bash
scripts/apply.sh --target ~/Projects/my-repo --mode augment
```

Apply install:

```bash
scripts/apply.sh --target ~/Projects/my-repo --mode augment --write
```

Sync managed assets after toolkit updates:

```bash
scripts/sync.sh --target ~/Projects/my-repo
scripts/sync.sh --target ~/Projects/my-repo --write
```

Bootstrap a new repo:

```bash
scripts/bootstrap-target.sh ~/Projects/my-new-repo --write
```

Managed assets:

1. `docs/just-talk-to-it-workflow.md`
2. Marker-based block in `AGENTS.md` (`BEGIN/END JUST_TALK_TO_IT`)

## v0.2 Commands

- `scripts/docs-list.sh` - docs index with `summary` + `read_when` hints
- `scripts/atomic-commit.sh` - path-scoped commit helper
- `scripts/escalate.sh` - escalation bundle with redaction and optional backend handoff
- `scripts/refactor-pass.sh` - maintenance pass report (optional write mode)
- `scripts/parallel-start.sh` - same-folder multi-session protocol planner (optional tmux)
- `scripts/propagate-pattern.sh` - cross-repo propagation plan and guarded apply mode

## Config Layer (Global + Local)

Precedence:

1. `<repo>/.just-talk-to-it/config.json`
2. `~/.just-talk-to-it/config.json`
3. Script defaults

Bootstrap global config:

```bash
mkdir -p ~/.just-talk-to-it
cp config/config.example.json ~/.just-talk-to-it/config.json
```

See [configuration.md](/Users/coding/Projects/just_talk_to_it/docs/configuration.md).

## Skill Wrappers

Claude skill wrappers are included in `.claude/skills/`:

- `/apply-just-talk-to-it`
- `/sync-just-talk-to-it`
- `/docs-list`
- `/atomic-commit`
- `/escalate`
- `/refactor-pass`
- `/parallel-start`
- `/propagate-pattern`

## Validation

Run full regression checks:

```bash
scripts/test.sh
```

Run script syntax checks:

```bash
bash -n scripts/*.sh scripts/lib/*.sh
```

## Releases

- Changelog: [CHANGELOG.md](/Users/coding/Projects/just_talk_to_it/CHANGELOG.md)
- Release process: [releasing.md](/Users/coding/Projects/just_talk_to_it/docs/releasing.md)
- Draft notes: [release-notes-v0.2.0-draft.md](/Users/coding/Projects/just_talk_to_it/docs/release-notes-v0.2.0-draft.md)
