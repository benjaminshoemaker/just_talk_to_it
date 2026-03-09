# Just Talk To It Workflow

This document is the canonical, conversation-first workflow for AI coding agents.

## Core Loop

Use this loop for most feature and bug work:

1. Clarify objective and constraints.
2. Ask for options and tradeoffs before edits.
3. Estimate blast radius (files, risk, verification).
4. Implement in small, reversible steps.
5. Verify with tests/checks.
6. Commit atomically with path-scoped changes.
7. Update docs when behavior changes.

## Prompt Patterns

Use short prompts with clear intent.

- `Give me 2-3 options with tradeoffs, and include a clear recommendation before editing.`
- `Estimate blast radius: files touched, risk level, verification plan.`
- `Implement option 2 in small reversible steps.`
- `Status update: done, pending, blockers.`
- `Write or update tests for this change now.`
- `Prepare a path-scoped atomic commit message and file list.`

For UI work, prefer screenshot + concise instruction over long prose.

## Safety Defaults

- Avoid destructive git operations unless explicitly approved.
- Prefer additive edits over large rewrites.
- Keep scope tight and changes reviewable.
- Interrupt and redirect if progress stalls.
- Do not overwrite unrelated local changes.

## Escalation Rules

Escalate to a stronger model/reviewer when one or more are true:

- Two or more failed implementation attempts.
- Root cause remains unclear after code + logs review.
- High-risk area (auth, billing, migrations, security boundaries).
- Architectural uncertainty with long-term consequences.

When escalating, include:

1. Problem statement.
2. Constraints.
3. Relevant files.
4. Attempt history and observed failures.

## Do Not Over-Engineer

Keep the workflow simple unless complexity is required.

- Do not add orchestration layers by default.
- Do not add subagents unless clear context isolation is needed.
- Do not create large plans for small or medium tasks.
- Prefer direct conversation, fast iteration, and clear checkpoints.
