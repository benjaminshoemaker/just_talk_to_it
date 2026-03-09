# Release Notes Draft - v0.2.0

## Highlights

v0.2.0 expands Just Talk To It from safe install/sync primitives to a practical conversation-first operator toolkit.

### New Commands

- `scripts/docs-list.sh` — docs index with `summary` + `read_when` hints and configurable strictness.
- `scripts/atomic-commit.sh` — path-scoped commit helper with dry-run and stage-only modes.
- `scripts/escalate.sh` — structured escalation bundle generator with redaction and optional backend integration.
- `scripts/refactor-pass.sh` — maintenance pass report (duplication/dead code/lint/outdated dependencies) with optional write mode.
- `scripts/parallel-start.sh` — same-folder parallel session planning (optional tmux setup).
- `scripts/propagate-pattern.sh` — cross-repo pattern propagation with patch-plan default and guarded write mode.

### New Configuration Layer

- Global config: `~/.just-talk-to-it/config.json`
- Repo-local override: `<repo>/.just-talk-to-it/config.json`
- Example config: `config/config.example.json`

### New Docs

- `docs/configuration.md`
- `docs/parallel-work-protocol.md`

### New Skill Wrappers

- `/docs-list`
- `/atomic-commit`
- `/escalate`
- `/refactor-pass`
- `/parallel-start`
- `/propagate-pattern`

## Upgrade Notes

- v0.1 install/sync behavior remains backward-compatible.
- New scripts are additive and opt-in.
- Dry-run remains the default for high-impact operations.

## Verification

Run:

```bash
scripts/test.sh
```

(Expanded suite now covers v0.2 commands and conflict paths.)
