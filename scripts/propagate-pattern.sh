#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/jtti-lib.sh
source "$SCRIPT_DIR/lib/jtti-lib.sh"

SEARCH_TEXT=""
REPLACE_TEXT=""
SEARCH_ROOT=""
MAX_DEPTH=""
REPO_PATTERN=""
WRITE=0
INCLUDE_DIRTY=0
INCLUDE_CURRENT=0
OUTPUT_DIR=""

RUN_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
RUN_TS_FS="$(date -u +"%Y%m%dT%H%M%SZ")"

OPS_JSON=""
CONFLICTS_JSON=""
ERRORS_JSON=""

planned_count=0
changed_count=0
skipped_count=0
conflicts_count=0
errors_count=0
matched_repos=0
matched_files=0

# repeated args
declare -a FILE_GLOBS=()

usage() {
  cat <<'USAGE'
Usage:
  scripts/propagate-pattern.sh --search-text "old" --replace-text "new" [options]

Options:
  --search-root <path>      Root path for repo discovery (default from config or ~/Projects)
  --max-depth <n>           Discovery depth for .git directories (default from config or 4)
  --file-glob <pattern>     File glob to scan via rg --files -g (repeatable, default '*.md')
  --repo-pattern <text>     Filter repos by basename substring
  --write                   Apply replacements (default is patch-plan only)
  --include-dirty           Allow writes in repos with uncommitted changes
  --include-current         Include current repo in discovery (default skips it)
  --output-dir <path>       Override output plan directory
USAGE
}

add_operation() {
  local id="$1"
  local path="$2"
  local action="$3"
  local status="$4"
  local reason="$5"

  local obj
  obj=$(printf '{"id":"%s","path":"%s","action":"%s","status":"%s","reason":"%s"}' \
    "$(jtti_json_escape "$id")" \
    "$(jtti_json_escape "$path")" \
    "$(jtti_json_escape "$action")" \
    "$(jtti_json_escape "$status")" \
    "$(jtti_json_escape "$reason")")

  OPS_JSON+="$obj"
  OPS_JSON+=$'\n'

  case "$status" in
    planned) planned_count=$((planned_count + 1)) ;;
    applied) changed_count=$((changed_count + 1)) ;;
    skipped) skipped_count=$((skipped_count + 1)) ;;
  esac
}

add_conflict() {
  local code="$1"
  local path="$2"
  local message="$3"

  local obj
  obj=$(printf '{"code":"%s","path":"%s","message":"%s"}' \
    "$(jtti_json_escape "$code")" \
    "$(jtti_json_escape "$path")" \
    "$(jtti_json_escape "$message")")

  CONFLICTS_JSON+="$obj"
  CONFLICTS_JSON+=$'\n'
  conflicts_count=$((conflicts_count + 1))
}

add_error() {
  local code="$1"
  local path="$2"
  local message="$3"

  local obj
  obj=$(printf '{"code":"%s","path":"%s","message":"%s"}' \
    "$(jtti_json_escape "$code")" \
    "$(jtti_json_escape "$path")" \
    "$(jtti_json_escape "$message")")

  ERRORS_JSON+="$obj"
  ERRORS_JSON+=$'\n'
  errors_count=$((errors_count + 1))
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --search-text)
        SEARCH_TEXT="${2:-}"
        shift 2
        ;;
      --replace-text)
        REPLACE_TEXT="${2:-}"
        shift 2
        ;;
      --search-root)
        SEARCH_ROOT="${2:-}"
        shift 2
        ;;
      --max-depth)
        MAX_DEPTH="${2:-}"
        shift 2
        ;;
      --file-glob)
        FILE_GLOBS+=("${2:-}")
        shift 2
        ;;
      --repo-pattern)
        REPO_PATTERN="${2:-}"
        shift 2
        ;;
      --write)
        WRITE=1
        shift
        ;;
      --include-dirty)
        INCLUDE_DIRTY=1
        shift
        ;;
      --include-current)
        INCLUDE_CURRENT=1
        shift
        ;;
      --output-dir)
        OUTPUT_DIR="${2:-}"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        echo "Unknown argument: $1" >&2
        usage >&2
        exit 1
        ;;
    esac
  done
}

write_report() {
  local path="$1"
  local ops_array conflicts_array errors_array
  ops_array=$(jtti_joined_json_array "$OPS_JSON")
  conflicts_array=$(jtti_joined_json_array "$CONFLICTS_JSON")
  errors_array=$(jtti_joined_json_array "$ERRORS_JSON")

  cat > "$path" <<JSON
{
  "version": "0.2.0",
  "search_root": "$(jtti_json_escape "$SEARCH_ROOT")",
  "dry_run": $( [[ "$WRITE" -eq 1 ]] && echo "false" || echo "true" ),
  "timestamp": "$RUN_TS",
  "summary": {
    "matched_repos": $matched_repos,
    "matched_files": $matched_files,
    "planned": $planned_count,
    "changed": $changed_count,
    "skipped": $skipped_count,
    "conflicts": $conflicts_count,
    "errors": $errors_count
  },
  "operations": $ops_array,
  "conflicts": $conflicts_array,
  "errors": $errors_array
}
JSON
}

parse_args "$@"

if [[ -z "$SEARCH_TEXT" || -z "$REPLACE_TEXT" ]]; then
  echo "--search-text and --replace-text are required" >&2
  exit 1
fi

CURRENT_REPO_ROOT=""
if CURRENT_REPO_ROOT=$(jtti_repo_root . 2>/dev/null); then
  :
else
  CURRENT_REPO_ROOT=""
fi

if [[ -z "$SEARCH_ROOT" ]]; then
  SEARCH_ROOT="$(jtti_config_get "propagate.search_root" "$HOME/Projects")"
fi
SEARCH_ROOT="$(jtti_expand_home_path "$SEARCH_ROOT")"
if [[ -z "$MAX_DEPTH" ]]; then
  MAX_DEPTH="$(jtti_config_get "propagate.max_depth" "4")"
fi
if [[ "${#FILE_GLOBS[@]}" -eq 0 ]]; then
  FILE_GLOBS=("*.md")
fi

if [[ ! -d "$SEARCH_ROOT" ]]; then
  echo "Search root not found: $SEARCH_ROOT" >&2
  exit 1
fi

if [[ -z "$OUTPUT_DIR" ]]; then
  base="${CURRENT_REPO_ROOT:-$PWD}"
  OUTPUT_DIR="$base/.just-talk-to-it/propagation/$RUN_TS_FS"
fi

mkdir -p "$OUTPUT_DIR"
PLAN_PATH="$OUTPUT_DIR/plan.md"
REPORT_PATH="$OUTPUT_DIR/report.json"

{
  echo "# Propagation Plan"
  echo
  echo "- Generated: $RUN_TS"
  echo "- Search root: $SEARCH_ROOT"
  echo "- Search text: \`$SEARCH_TEXT\`"
  echo "- Replace text: \`$REPLACE_TEXT\`"
  echo "- Mode: $( [[ "$WRITE" -eq 1 ]] && echo "write" || echo "plan-only" )"
  echo
} > "$PLAN_PATH"

while IFS= read -r git_dir; do
  [[ -z "$git_dir" ]] && continue
  repo="$(dirname "$git_dir")"

  if [[ "$INCLUDE_CURRENT" -eq 0 && -n "$CURRENT_REPO_ROOT" && "$repo" == "$CURRENT_REPO_ROOT" ]]; then
    add_operation "repo" "$repo" "scan_repo" "skipped" "current_repo_skipped"
    continue
  fi

  repo_base="$(basename "$repo")"
  if [[ -n "$REPO_PATTERN" && "$repo_base" != *"$REPO_PATTERN"* ]]; then
    add_operation "repo" "$repo" "scan_repo" "skipped" "repo_pattern_mismatch"
    continue
  fi

  if [[ "$WRITE" -eq 1 && "$INCLUDE_DIRTY" -eq 0 ]]; then
    if [[ -n "$(git -C "$repo" status --porcelain 2>/dev/null)" ]]; then
      add_conflict "dirty_repo" "$repo" "Repo has uncommitted changes; skipped (use --include-dirty)"
      continue
    fi
  fi

  repo_match_count=0
  file_section=""

  declare -a files=()
  while IFS= read -r rel; do
    [[ -z "$rel" ]] && continue
    files+=("$rel")
  done < <(
    cd "$repo"
    for g in "${FILE_GLOBS[@]}"; do
      rg --files -g "$g" 2>/dev/null || true
    done | sort -u
  )

  for rel in "${files[@]}"; do
    full="$repo/$rel"
    [[ -f "$full" ]] || continue
    if grep -Fq "$SEARCH_TEXT" "$full"; then
      occ=$(grep -Fo "$SEARCH_TEXT" "$full" | wc -l | tr -d ' ')
      repo_match_count=$((repo_match_count + occ))
      matched_files=$((matched_files + 1))

      if [[ "$WRITE" -eq 1 ]]; then
        backup="$repo/.just-talk-to-it/backups/propagate-$RUN_TS_FS/$rel"
        mkdir -p "$(dirname "$backup")"
        cp "$full" "$backup" || {
          add_error "backup_failed" "$full" "Failed to back up before write"
          continue
        }

        before_hash=$(jtti_sha256_file "$full")
        SEARCH_ENV="$SEARCH_TEXT" REPLACE_ENV="$REPLACE_TEXT" perl -0777 -i -pe 's/\Q$ENV{SEARCH_ENV}\E/$ENV{REPLACE_ENV}/g' "$full"
        after_hash=$(jtti_sha256_file "$full")

        if [[ "$before_hash" != "$after_hash" ]]; then
          add_operation "file" "$repo/$rel" "propagate_replace" "applied" "replaced"
        else
          add_operation "file" "$repo/$rel" "propagate_replace" "skipped" "no_change_after_replace"
        fi
      else
        add_operation "file" "$repo/$rel" "propagate_replace" "planned" "match_found"
      fi

      file_section+="  - $rel (matches: $occ)"$'\n'
    fi
  done

  if [[ "$repo_match_count" -gt 0 ]]; then
    matched_repos=$((matched_repos + 1))
    {
      echo "## $repo"
      echo
      echo "- Total matches: $repo_match_count"
      echo
      echo "$file_section"
      echo
    } >> "$PLAN_PATH"
  else
    add_operation "repo" "$repo" "scan_repo" "skipped" "no_matches"
  fi

done < <(find "$SEARCH_ROOT" -maxdepth "$MAX_DEPTH" -type d -name .git 2>/dev/null | sort)

write_report "$REPORT_PATH"

echo "PROPAGATION $( [[ "$WRITE" -eq 1 ]] && echo "APPLY" || echo "PLAN" ) COMPLETE"
echo "Plan:   $PLAN_PATH"
echo "Report: $REPORT_PATH"
echo "Matched repos: $matched_repos"
echo "Matched files: $matched_files"
echo "Planned: $planned_count Changed: $changed_count Skipped: $skipped_count Conflicts: $conflicts_count Errors: $errors_count"

if [[ "$errors_count" -gt 0 ]]; then
  exit 1
fi
if [[ "$conflicts_count" -gt 0 ]]; then
  exit 2
fi

exit 0
