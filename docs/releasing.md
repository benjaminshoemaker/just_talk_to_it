# Releasing

This project follows Semantic Versioning:

- `MAJOR`: Breaking behavior or contract changes.
- `MINOR`: Backward-compatible features.
- `PATCH`: Backward-compatible fixes/docs/test updates.

## Release Checklist

1. Run verification:

```bash
bash -n scripts/apply.sh scripts/sync.sh scripts/bootstrap-target.sh scripts/test.sh
scripts/test.sh
```

2. Review changes:

```bash
git status
git --no-pager diff --stat
```

3. Update `CHANGELOG.md`:
- Move entries from `Unreleased` to a new version section.
- Add release date.

4. Tag release:

```bash
git tag -a vX.Y.Z -m "Release vX.Y.Z"
```

5. Push commit and tag:

```bash
git push origin <branch>
git push origin vX.Y.Z
```

## Compatibility Rules

For `scripts/apply.sh` and `scripts/sync.sh`:

- Do not remove existing flags without a major version bump.
- Keep dry-run as default behavior.
- Preserve non-destructive semantics for existing repos.
- Preserve marker-based AGENTS updates (no full-file rewrites).

## Post-Release

- Verify tag is visible in remote.
- Smoke-test install/sync from a fresh temp repo.
