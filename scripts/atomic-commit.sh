#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/jtti-lib.sh
source "$SCRIPT_DIR/lib/jtti-lib.sh"

REPO="."
MESSAGE=""
DRY_RUN=0
NO_COMMIT=0

declare -a PATHS=()

default_usage() {
  cat <<'USAGE'
Usage:
  scripts/atomic-commit.sh --message "<commit message>" --path <file> [--path <file> ...] [--repo <repo>] [--dry-run] [--no-commit]

Behavior:
  - Stages only the provided paths with `git add -A -- <path>`
  - Commits only those paths with `git commit -m ... -- <path>...`
  - Dry-run prints commands without modifying git state
USAGE
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --repo)
        REPO="${2:-}"
        shift 2
        ;;
      --message|-m)
        MESSAGE="${2:-}"
        shift 2
        ;;
      --path)
        PATHS+=("${2:-}")
        shift 2
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      --no-commit)
        NO_COMMIT=1
        shift
        ;;
      -h|--help)
        default_usage
        exit 0
        ;;
      *)
        echo "Unknown argument: $1" >&2
        default_usage >&2
        exit 1
        ;;
    esac
  done
}

parse_args "$@"

if [[ "${#PATHS[@]}" -eq 0 ]]; then
  echo "At least one --path is required" >&2
  exit 1
fi

if [[ "$NO_COMMIT" -eq 0 && -z "$MESSAGE" ]]; then
  echo "--message is required unless --no-commit is set" >&2
  exit 1
fi

REPO_ROOT="$(jtti_repo_root "$REPO")"

# Validate paths and normalize to relative path strings.
declare -a REL_PATHS=()
for p in "${PATHS[@]}"; do
  [[ -z "$p" ]] && continue

  if [[ "$p" == /* ]]; then
    case "$p" in
      "$REPO_ROOT"/*) p="${p#$REPO_ROOT/}" ;;
      *)
        echo "Path outside repository: $p" >&2
        exit 1
        ;;
    esac
  fi

  if [[ "$p" == *".."* ]]; then
    echo "Parent-directory segments are not allowed in --path: $p" >&2
    exit 1
  fi

  if [[ -e "$REPO_ROOT/$p" ]]; then
    :
  elif git -C "$REPO_ROOT" ls-files --error-unmatch -- "$p" >/dev/null 2>&1; then
    :
  else
    echo "Path not found or tracked: $p" >&2
    exit 1
  fi

  REL_PATHS+=("$p")
done

if [[ "${#REL_PATHS[@]}" -eq 0 ]]; then
  echo "No valid --path entries found" >&2
  exit 1
fi

jtti_note "Repository: $REPO_ROOT"
jtti_note "Paths: ${REL_PATHS[*]}"

for p in "${REL_PATHS[@]}"; do
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "DRY RUN: git -C '$REPO_ROOT' add -A -- '$p'"
  else
    git -C "$REPO_ROOT" add -A -- "$p"
  fi
done

if [[ "$NO_COMMIT" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "DRY RUN: staged selected paths only"
  else
    jtti_note "Staged selected paths. No commit created (--no-commit)."
  fi
  exit 0
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "DRY RUN: git -C '$REPO_ROOT' commit -m '$MESSAGE' -- ${REL_PATHS[*]}"
  exit 0
fi

if git -C "$REPO_ROOT" diff --cached --quiet -- "${REL_PATHS[@]}"; then
  echo "No staged changes found for selected paths; nothing to commit." >&2
  exit 1
fi

git -C "$REPO_ROOT" commit -m "$MESSAGE" -- "${REL_PATHS[@]}"

commit_sha=$(git -C "$REPO_ROOT" rev-parse --short HEAD)
jtti_note "Created commit $commit_sha"
