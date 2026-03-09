# Parallel Work Protocol

Default strategy: same-folder multi-session.

## Goals

- Run multiple AI sessions in parallel without heavy orchestration.
- Reduce merge friction by limiting overlapping file edits.
- Keep reviewability high via scoped commits.

## Rules

1. One task per session.
2. Ask for options + recommendation before non-trivial edits.
3. Estimate blast radius before implementation.
4. Prefer small reversible commits.
5. Request periodic status updates.
6. Avoid touching files already in active work by another session.
7. Escalate stuck work with a structured bundle instead of blind retries.

## Coordination Signals

Use simple notes in your terminal/session titles:

- `S1 auth fix`
- `S2 billing tests`
- `S3 docs refactor`

If two sessions collide on files, pause one and re-scope.

## Optional tmux Mode

Use `scripts/parallel-start.sh --tmux` to create a multi-window session rooted in the same repo.
