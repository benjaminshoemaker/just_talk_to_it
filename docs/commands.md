# Command Reference

## Install / Sync

- `scripts/apply.sh --target <repo> --mode new|augment [--write]`
- `scripts/sync.sh --target <repo> [--write]`
- `scripts/bootstrap-target.sh <repo> [apply flags]`

## Operator Commands

- `scripts/docs-list.sh [--target <repo>] [--strictness warning|error|off]`
- `scripts/atomic-commit.sh --message "..." --path <file> [--path <file> ...] [--repo <repo>] [--dry-run] [--no-commit]`
- `scripts/escalate.sh --target <repo> --title "..." --problem "..." [--constraint "..."] [--attempt "..."] [--file <path>] [--glob <pattern>] [--backend bundle|codex|oracle] [--write] [--run-backend]`
- `scripts/refactor-pass.sh [--target <repo>] [--write]`
- `scripts/parallel-start.sh [--target <repo>] [--sessions N] [--tmux] [--name-prefix <prefix>]`
- `scripts/propagate-pattern.sh --search-text "old" --replace-text "new" [--search-root <path>] [--max-depth N] [--file-glob <pattern>] [--repo-pattern <text>] [--write] [--include-dirty] [--include-current]`

## Test

- `scripts/test.sh`
