# AGENTS.md

## Working Style

- Prefer short, direct prompts.
- Discuss options before non-trivial edits.
- Estimate blast radius before implementation.
- Keep commits atomic and path-scoped.
- Add tests after each behavior change.
- Keep docs updated as behavior changes.

## Guardrails

- No destructive git operations without explicit user approval.
- Do not revert or remove changes you did not author unless requested.
- Prefer CLI tools over heavy MCP integrations when both can solve the task.

## Prompt Patterns

- "Give me 2-3 options with tradeoffs, and include a clear recommendation before editing."
- "Estimate blast radius: files, risks, verification plan."
- "Implement in small reversible steps."
- "Write/update tests now."
- "Status update: done, pending, blockers."
