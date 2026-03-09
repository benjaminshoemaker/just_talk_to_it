# Changelog

All notable changes to this project will be documented in this file.

The format is based on Keep a Changelog, and this project follows Semantic Versioning.

## [Unreleased]

### Added
- Canonical conversation-first workflow doc at `docs/just-talk-to-it-workflow.md`.
- `scripts/apply.sh` for safe install into new or existing repos.
- `scripts/sync.sh` for hash-aware managed-file sync.
- `scripts/bootstrap-target.sh` wrapper for new-repo bootstrapping.
- Marker-based AGENTS block template at `scripts/templates/agents-block.md`.
- v0.2 command scripts:
  - `scripts/docs-list.sh`
  - `scripts/atomic-commit.sh`
  - `scripts/escalate.sh`
  - `scripts/refactor-pass.sh`
  - `scripts/parallel-start.sh`
  - `scripts/propagate-pattern.sh`
- Shared script utilities: `scripts/lib/jtti-lib.sh`
- Config template: `config/config.example.json`
- New docs:
  - `docs/configuration.md`
  - `docs/parallel-work-protocol.md`
  - `docs/release-notes-v0.2.0-draft.md`
- Expanded regression test coverage in `scripts/test.sh`.
- Claude skill wrappers:
  - `.claude/skills/apply-just-talk-to-it/SKILL.md`
  - `.claude/skills/sync-just-talk-to-it/SKILL.md`
  - `.claude/skills/docs-list/SKILL.md`
  - `.claude/skills/atomic-commit/SKILL.md`
  - `.claude/skills/escalate/SKILL.md`
  - `.claude/skills/refactor-pass/SKILL.md`
  - `.claude/skills/parallel-start/SKILL.md`
  - `.claude/skills/propagate-pattern/SKILL.md`
- Release process documentation in `docs/releasing.md`.

## [0.1.0] - 2026-03-09

### Added
- Initial baseline release of the Just Talk To It toolkit.
