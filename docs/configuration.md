# Configuration

Just Talk To It supports both global and repo-local configuration.

Precedence:

1. Repo-local: `<repo>/.just-talk-to-it/config.json`
2. User-global: `~/.just-talk-to-it/config.json`
3. Script defaults

## Bootstrap

```bash
mkdir -p ~/.just-talk-to-it
cp config/config.example.json ~/.just-talk-to-it/config.json
```

For repo-local overrides:

```bash
mkdir -p .just-talk-to-it
cp config/config.example.json .just-talk-to-it/config.json
```

## Keys

- `docs.strictness`: `warning` | `error` | `off`
- `docs.exclude_dirs_csv`: comma-separated folder names excluded by `docs-list`
- `parallel.default_sessions`: default session count for `parallel-start`
- `propagate.search_root`: default root for repo discovery in `propagate-pattern`
- `propagate.max_depth`: max discovery depth for `.git` folders
- `escalate.default_backend`: `bundle` | `codex` | `oracle`
- `escalate.max_file_chars`: max chars per file included in escalation bundle
- `escalate.redact_path_substrings_csv`: comma-separated sensitive substrings to skip by path
- `refactor.large_file_lines`: line threshold for large file reporting
