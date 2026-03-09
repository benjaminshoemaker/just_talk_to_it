#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/jtti-lib.sh
source "$SCRIPT_DIR/lib/jtti-lib.sh"

TARGET="."
TITLE=""
PROBLEM=""
BACKEND=""
WRITE=0
RUN_BACKEND=0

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

files_included=0
files_skipped_sensitive=0

max_file_chars=20000

report_path="/tmp/just-talk-to-it-last-escalate-report.json"

# Repeated args
declare -a CONSTRAINTS=()
declare -a ATTEMPTS=()
declare -a EXPLICIT_FILES=()
declare -a GLOBS=()

default_usage() {
  cat <<'USAGE'
Usage:
  scripts/escalate.sh --target <repo> --title "..." --problem "..." [options]

Options:
  --constraint "..."   Add a constraint (repeatable)
  --attempt "..."      Add prior attempt summary (repeatable)
  --file <path>         Include explicit file (repeatable)
  --glob <pattern>      Include glob via rg --files -g (repeatable)
  --backend bundle|codex|oracle (default from config, else bundle)
  --write               Write escalation bundle to target repo
  --run-backend         Attempt backend invocation (oracle only currently)

Defaults:
  dry-run unless --write is provided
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
      --target)
        TARGET="${2:-}"
        shift 2
        ;;
      --title)
        TITLE="${2:-}"
        shift 2
        ;;
      --problem)
        PROBLEM="${2:-}"
        shift 2
        ;;
      --constraint)
        CONSTRAINTS+=("${2:-}")
        shift 2
        ;;
      --attempt)
        ATTEMPTS+=("${2:-}")
        shift 2
        ;;
      --file)
        EXPLICIT_FILES+=("${2:-}")
        shift 2
        ;;
      --glob)
        GLOBS+=("${2:-}")
        shift 2
        ;;
      --backend)
        BACKEND="${2:-}"
        shift 2
        ;;
      --write)
        WRITE=1
        shift
        ;;
      --run-backend)
        RUN_BACKEND=1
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

redact_content() {
  local file="$1"
  perl -pe '
    if (/PRIVATE KEY/) {
      $_ = "[REDACTED: PRIVATE KEY MATERIAL]\n";
      next;
    }
    s/AKIA[0-9A-Z]{16}/[REDACTED_AWS_KEY]/g;
    s/sk-[A-Za-z0-9_-]{10,}/[REDACTED_OPENAI_KEY]/g;
    s/((API[_-]?KEY|ACCESS[_-]?TOKEN|SECRET|PASSWORD|PRIVATE[_-]?KEY)[A-Za-z0-9_-]*\s*[:=]\s*).*/$1[REDACTED]/ig;
  ' "$file"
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
  "target": "$(jtti_json_escape "$REPO_ROOT")",
  "dry_run": $( [[ "$WRITE" -eq 1 ]] && echo "false" || echo "true" ),
  "backend": "$(jtti_json_escape "$BACKEND")",
  "timestamp": "${RUN_TS}",
  "summary": {
    "planned": ${planned_count},
    "changed": ${changed_count},
    "skipped": ${skipped_count},
    "conflicts": ${conflicts_count},
    "errors": ${errors_count},
    "files_included": ${files_included},
    "files_skipped_sensitive": ${files_skipped_sensitive}
  },
  "operations": ${ops_array},
  "conflicts": ${conflicts_array},
  "errors": ${errors_array}
}
JSON
}

parse_args "$@"
REPO_ROOT="$(jtti_repo_root "$TARGET")"

if [[ -z "$BACKEND" ]]; then
  BACKEND="$(jtti_config_get "escalate.default_backend" "bundle" "$REPO_ROOT")"
fi

if [[ "$BACKEND" != "bundle" && "$BACKEND" != "codex" && "$BACKEND" != "oracle" ]]; then
  echo "Invalid --backend '$BACKEND' (expected bundle|codex|oracle)" >&2
  exit 1
fi

if [[ -z "$TITLE" || -z "$PROBLEM" ]]; then
  echo "--title and --problem are required" >&2
  exit 1
fi

max_file_chars="$(jtti_config_get "escalate.max_file_chars" "20000" "$REPO_ROOT")"
redact_csv="$(jtti_config_get "escalate.redact_path_substrings_csv" "" "$REPO_ROOT")"
declare -a redact_substrings=()
IFS=',' read -r -a redact_substrings <<< "$redact_csv"

OUT_DIR="$REPO_ROOT/.just-talk-to-it/escalations/$RUN_TS_FS"
BUNDLE_PATH="$OUT_DIR/bundle.md"
META_PATH="$OUT_DIR/meta.json"

# Collect candidate files (explicit + glob).
declare -a candidates=()
seen_list=""

seen_contains() {
  local item="$1"
  printf '%s\n' "$seen_list" | grep -Fx -- "$item" >/dev/null 2>&1
}

seen_add() {
  local item="$1"
  seen_list+="$item"$'\n'
}

for f in "${EXPLICIT_FILES[@]-}"; do
  [[ -z "$f" ]] && continue
  if [[ "$f" == /* ]]; then
    case "$f" in
      "$REPO_ROOT"/*) f="${f#$REPO_ROOT/}" ;;
      *)
        add_conflict "path_outside_repo" "$f" "Explicit file path outside repo; skipped"
        continue
        ;;
    esac
  fi
  if [[ -f "$REPO_ROOT/$f" ]]; then
    if ! seen_contains "$f"; then
      seen_add "$f"
      candidates+=("$f")
    fi
  else
    add_conflict "missing_file" "$f" "Explicit file not found; skipped"
  fi
done

for g in "${GLOBS[@]-}"; do
  [[ -z "$g" ]] && continue
  while IFS= read -r rel; do
    [[ -z "$rel" ]] && continue
    if ! seen_contains "$rel"; then
      seen_add "$rel"
      candidates+=("$rel")
    fi
  done < <(cd "$REPO_ROOT" && rg --files -g "$g" 2>/dev/null || true)
done

if [[ "${#candidates[@]}" -eq 0 ]]; then
  add_operation "bundle" "(none)" "create_bundle" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "no_files_provided"
fi

if [[ "$WRITE" -eq 1 ]]; then
  mkdir -p "$OUT_DIR"
fi

# Build bundle content in tmp file first.
bundle_tmp=$(mktemp)
{
  echo "# Escalation Bundle"
  echo
  echo "- Title: $TITLE"
  echo "- Generated: $RUN_TS"
  echo "- Repo: $REPO_ROOT"
  echo "- Backend: $BACKEND"
  echo
  echo "## Problem"
  echo
  echo "$PROBLEM"
  echo

  if [[ "${#CONSTRAINTS[@]}" -gt 0 ]]; then
    echo "## Constraints"
    echo
    for c in "${CONSTRAINTS[@]-}"; do
      [[ -z "$c" ]] && continue
      echo "- $c"
    done
    echo
  fi

  if [[ "${#ATTEMPTS[@]}" -gt 0 ]]; then
    echo "## Prior Attempts"
    echo
    for a in "${ATTEMPTS[@]-}"; do
      [[ -z "$a" ]] && continue
      echo "- $a"
    done
    echo
  fi

  echo "## Git Snapshot"
  echo
  echo "- HEAD: $(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo
  echo '```text'
  git -C "$REPO_ROOT" status --short 2>/dev/null || true
  echo '```'
  echo

  if [[ "${#candidates[@]}" -gt 0 ]]; then
    echo "## Included Files"
    echo
  fi

  for rel in "${candidates[@]-}"; do
    [[ -f "$REPO_ROOT/$rel" ]] || continue

    if jtti_is_sensitive_path "$rel" "${redact_substrings[@]-}"; then
      add_operation "file" "$rel" "include_file" "skipped" "sensitive_path"
      files_skipped_sensitive=$((files_skipped_sensitive + 1))
      continue
    fi

    add_operation "file" "$rel" "include_file" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "included"
    files_included=$((files_included + 1))

    ext="${rel##*.}"
    [[ "$ext" == "$rel" ]] && ext="text"

    echo "### $rel"
    echo
    echo "\`\`\`$ext"
    redacted=$(redact_content "$REPO_ROOT/$rel")
    if [[ ${#redacted} -gt "$max_file_chars" ]]; then
      printf '%s\n' "${redacted:0:max_file_chars}"
      echo "... [TRUNCATED at $max_file_chars chars]"
    else
      printf '%s\n' "$redacted"
    fi
    echo "\`\`\`"
    echo
  done

  echo "## Escalation Request"
  echo
  echo "Please provide:"
  echo "1. Root cause hypothesis"
  echo "2. Recommended fix (with rationale)"
  echo "3. Risks and verification plan"
} > "$bundle_tmp"

if [[ "$WRITE" -eq 1 ]]; then
  cp "$bundle_tmp" "$BUNDLE_PATH"
  cat > "$META_PATH" <<JSON
{
  "title": "$(jtti_json_escape "$TITLE")",
  "backend": "$(jtti_json_escape "$BACKEND")",
  "created_at": "$RUN_TS",
  "repo": "$(jtti_json_escape "$REPO_ROOT")",
  "bundle": "$(jtti_json_escape "$BUNDLE_PATH")",
  "files_included": $files_included,
  "files_skipped_sensitive": $files_skipped_sensitive
}
JSON

  report_path="$OUT_DIR/report.json"
  write_report "$report_path"
else
  write_report "$report_path"
fi

rm -f "$bundle_tmp"

if [[ "$WRITE" -eq 1 && "$RUN_BACKEND" -eq 1 ]]; then
  case "$BACKEND" in
    bundle)
      add_operation "backend" "bundle" "run_backend" "skipped" "bundle_backend_noop"
      ;;
    codex)
      add_conflict "backend_run_unsupported" "codex" "Automatic codex invocation is not implemented; use the generated bundle manually"
      ;;
    oracle)
      if jtti_command_exists npx; then
        if npx -y @steipete/oracle --render --copy -p "Review escalation bundle at $BUNDLE_PATH and provide recommendation." --file "$BUNDLE_PATH" >/dev/null 2>&1; then
          add_operation "backend" "oracle" "run_backend" "applied" "oracle_invoked"
        else
          add_conflict "backend_run_failed" "oracle" "Oracle invocation failed; use bundle manually"
        fi
      else
        add_conflict "backend_missing" "oracle" "npx is not available"
      fi
      ;;
  esac

  # Rewrite report if backend run changed state.
  write_report "$report_path"
fi

if [[ "$WRITE" -eq 1 ]]; then
  echo "ESCALATION BUNDLE CREATED"
  echo "Bundle: $BUNDLE_PATH"
  echo "Meta:   $META_PATH"
  echo "Report: $report_path"
else
  echo "DRY RUN COMPLETE"
  echo "Report: $report_path"
fi

echo "Backend: $BACKEND"
echo "Included files: $files_included"
echo "Sensitive skipped: $files_skipped_sensitive"
echo "Planned: $planned_count Changed: $changed_count Skipped: $skipped_count Conflicts: $conflicts_count Errors: $errors_count"

if [[ "$errors_count" -gt 0 ]]; then
  exit 1
fi
if [[ "$conflicts_count" -gt 0 ]]; then
  exit 2
fi

exit 0
