#!/usr/bin/env bash
set -euo pipefail

PACK_VERSION="0.1.0"
BEGIN_MARKER="<!-- BEGIN JUST_TALK_TO_IT -->"
END_MARKER="<!-- END JUST_TALK_TO_IT -->"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACK_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE_WORKFLOW="$PACK_ROOT/docs/just-talk-to-it-workflow.md"
SOURCE_BLOCK="$SCRIPT_DIR/templates/agents-block.md"

TARGET=""
MODE="augment"
WRITE=0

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

workflow_state="unmanaged"
workflow_hash=""
agents_state="unmanaged"
agents_block_hash=""

usage() {
  cat <<'USAGE'
Usage:
  scripts/apply.sh --target <path> [--mode new|augment] [--write]

Defaults:
  --mode augment
  dry-run unless --write is provided

Examples:
  scripts/apply.sh --target ~/Projects/my-app
  scripts/apply.sh --target ~/Projects/my-app --mode new --write
USAGE
}

json_escape() {
  local s="$1"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

sha256_file() {
  shasum -a 256 "$1" | awk '{print $1}'
}

sha256_normalized_stream() {
  sed 's/[[:space:]]\+$//' | shasum -a 256 | awk '{print $1}'
}

joined_json_array() {
  local lines="$1"
  local joined
  joined=$(printf '%s' "$lines" | sed '/^$/d' | paste -sd ',' -)
  if [[ -n "$joined" ]]; then
    printf '[%s]' "$joined"
  else
    printf '[]'
  fi
}

add_operation() {
  local id="$1"
  local path="$2"
  local action="$3"
  local status="$4"
  local reason="$5"

  local obj
  obj=$(printf '{"id":"%s","path":"%s","action":"%s","status":"%s","reason":"%s"}' \
    "$(json_escape "$id")" \
    "$(json_escape "$path")" \
    "$(json_escape "$action")" \
    "$(json_escape "$status")" \
    "$(json_escape "$reason")")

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
    "$(json_escape "$code")" \
    "$(json_escape "$path")" \
    "$(json_escape "$message")")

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
    "$(json_escape "$code")" \
    "$(json_escape "$path")" \
    "$(json_escape "$message")")

  ERRORS_JSON+="$obj"
  ERRORS_JSON+=$'\n'
  errors_count=$((errors_count + 1))
}

extract_marked_block() {
  local file="$1"
  awk -v b="$BEGIN_MARKER" -v e="$END_MARKER" '
    $0 == b { in_block = 1 }
    in_block { print }
    in_block && $0 == e { exit }
  ' "$file"
}

markers_are_valid() {
  local file="$1"
  local begin_count end_count begin_line end_line

  begin_count=$(grep -cF "$BEGIN_MARKER" "$file" || true)
  end_count=$(grep -cF "$END_MARKER" "$file" || true)

  if [[ "$begin_count" -ne 1 || "$end_count" -ne 1 ]]; then
    return 1
  fi

  begin_line=$(grep -nF "$BEGIN_MARKER" "$file" | head -1 | cut -d: -f1)
  end_line=$(grep -nF "$END_MARKER" "$file" | head -1 | cut -d: -f1)

  [[ "$begin_line" -lt "$end_line" ]]
}

replace_marked_block() {
  local file="$1"
  local tmp
  tmp=$(mktemp)

  awk -v b="$BEGIN_MARKER" -v e="$END_MARKER" -v block_file="$SOURCE_BLOCK" '
    BEGIN {
      block = ""
      while ((getline line < block_file) > 0) {
        block = block line "\n"
      }
      close(block_file)
    }
    {
      if (!in_block && $0 == b) {
        printf "%s", block
        in_block = 1
        next
      }

      if (in_block) {
        if ($0 == e) {
          in_block = 0
        }
        next
      }

      print
    }
  ' "$file" > "$tmp"

  mv "$tmp" "$file"
}

ensure_parent_dir() {
  local path="$1"
  mkdir -p "$(dirname "$path")"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --target)
        TARGET="${2:-}"
        shift 2
        ;;
      --mode)
        MODE="${2:-}"
        shift 2
        ;;
      --write)
        WRITE=1
        shift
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

  if [[ -z "$TARGET" ]]; then
    echo "Missing required --target <path>" >&2
    usage >&2
    exit 1
  fi

  if [[ "$MODE" != "new" && "$MODE" != "augment" ]]; then
    echo "Invalid --mode: $MODE (expected new|augment)" >&2
    exit 1
  fi
}

write_report() {
  local report_path="$1"

  local ops_array conflicts_array errors_array
  ops_array=$(joined_json_array "$OPS_JSON")
  conflicts_array=$(joined_json_array "$CONFLICTS_JSON")
  errors_array=$(joined_json_array "$ERRORS_JSON")

  cat > "$report_path" <<JSON
{
  "version": "${PACK_VERSION}",
  "target": "$(json_escape "$TARGET_ABS")",
  "mode": "${MODE}",
  "dry_run": $( [[ "$WRITE" -eq 1 ]] && echo "false" || echo "true" ),
  "timestamp": "${RUN_TS}",
  "summary": {
    "planned": ${planned_count},
    "changed": ${changed_count},
    "skipped": ${skipped_count},
    "conflicts": ${conflicts_count},
    "errors": ${errors_count}
  },
  "operations": ${ops_array},
  "conflicts": ${conflicts_array},
  "errors": ${errors_array}
}
JSON
}

write_manifest() {
  local manifest_path="$1"
  local installed_at="$2"

  cat > "$manifest_path" <<JSON
{
  "schema_version": "1.0",
  "pack_version": "${PACK_VERSION}",
  "installed_at": "${installed_at}",
  "updated_at": "${RUN_TS}",
  "target_root": "$(json_escape "$TARGET_ABS")",
  "mode": "${MODE}",
  "managed": {
    "workflow_doc": {
      "path": "docs/just-talk-to-it-workflow.md",
      "state": "${workflow_state}",
      "hash": "${workflow_hash}"
    },
    "agents_block": {
      "path": "AGENTS.md",
      "begin_marker": "$(json_escape "$BEGIN_MARKER")",
      "end_marker": "$(json_escape "$END_MARKER")",
      "state": "${agents_state}",
      "block_hash": "${agents_block_hash}"
    }
  }
}
JSON
}

parse_args "$@"

if [[ ! -f "$SOURCE_WORKFLOW" || ! -f "$SOURCE_BLOCK" ]]; then
  echo "Pack source files missing. Expected:" >&2
  echo "  - $SOURCE_WORKFLOW" >&2
  echo "  - $SOURCE_BLOCK" >&2
  exit 1
fi

if [[ ! -d "$TARGET" ]]; then
  echo "Invalid target: directory not found: $TARGET" >&2
  exit 1
fi

TARGET_ABS="$(cd "$TARGET" && pwd)"

if [[ ! -d "$TARGET_ABS/.git" ]]; then
  echo "Invalid target: $TARGET_ABS is not a git repository root (missing .git/)" >&2
  exit 1
fi

META_DIR="$TARGET_ABS/.just-talk-to-it"
REPORT_PATH="$META_DIR/last-apply-report.json"
MANIFEST_PATH="$META_DIR/install.json"
BACKUP_DIR="$META_DIR/backups/$RUN_TS_FS"

template_block_hash="sha256:$(cat "$SOURCE_BLOCK" | sha256_normalized_stream)"
source_workflow_hash="sha256:$(sha256_file "$SOURCE_WORKFLOW")"

# --- workflow doc operation ---
TARGET_WORKFLOW="$TARGET_ABS/docs/just-talk-to-it-workflow.md"

if [[ -d "$TARGET_WORKFLOW" ]]; then
  add_conflict "path_is_directory" "docs/just-talk-to-it-workflow.md" "Expected file but found directory"
else
  if [[ -f "$TARGET_WORKFLOW" ]]; then
    target_workflow_hash="sha256:$(sha256_file "$TARGET_WORKFLOW")"
    add_operation "workflow_doc" "docs/just-talk-to-it-workflow.md" "skip_exists" "skipped" "existing_file"

    if [[ "$target_workflow_hash" == "$source_workflow_hash" ]]; then
      workflow_state="managed"
      workflow_hash="$target_workflow_hash"
    else
      workflow_state="unmanaged"
      workflow_hash="$target_workflow_hash"
    fi
  else
    add_operation "workflow_doc" "docs/just-talk-to-it-workflow.md" "create_file" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "missing_file"

    if [[ "$WRITE" -eq 1 ]]; then
      ensure_parent_dir "$TARGET_WORKFLOW"
      cp "$SOURCE_WORKFLOW" "$TARGET_WORKFLOW"
    fi

    workflow_state="managed"
    workflow_hash="$source_workflow_hash"
  fi
fi

# --- AGENTS block operation ---
TARGET_AGENTS="$TARGET_ABS/AGENTS.md"

if [[ -d "$TARGET_AGENTS" ]]; then
  add_conflict "path_is_directory" "AGENTS.md" "Expected file but found directory"
else
  if [[ ! -f "$TARGET_AGENTS" ]]; then
    add_operation "agents_block" "AGENTS.md" "create_file" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "file_missing"

    if [[ "$WRITE" -eq 1 ]]; then
      printf '# AGENTS.md\n\n' > "$TARGET_AGENTS"
      cat "$SOURCE_BLOCK" >> "$TARGET_AGENTS"
      printf '\n' >> "$TARGET_AGENTS"
    fi

    agents_state="managed"
    agents_block_hash="$template_block_hash"
  else
    begin_count=$(grep -cF "$BEGIN_MARKER" "$TARGET_AGENTS" || true)
    end_count=$(grep -cF "$END_MARKER" "$TARGET_AGENTS" || true)

    if [[ "$begin_count" -eq 0 && "$end_count" -eq 0 ]]; then
      add_operation "agents_block" "AGENTS.md" "append_block" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "markers_missing"

      if [[ "$WRITE" -eq 1 ]]; then
        mkdir -p "$BACKUP_DIR"
        cp "$TARGET_AGENTS" "$BACKUP_DIR/AGENTS.md" || {
          add_error "backup_failed" "AGENTS.md" "Failed to back up AGENTS.md"
          mkdir -p "$META_DIR"
          write_report "$REPORT_PATH"
          exit 1
        }

        if [[ -s "$TARGET_AGENTS" ]]; then
          if [[ "$(tail -c 1 "$TARGET_AGENTS" 2>/dev/null || true)" != $'\n' ]]; then
            printf '\n' >> "$TARGET_AGENTS"
          fi
          printf '\n' >> "$TARGET_AGENTS"
        fi
        cat "$SOURCE_BLOCK" >> "$TARGET_AGENTS"
        printf '\n' >> "$TARGET_AGENTS"
      fi

      agents_state="managed"
      agents_block_hash="$template_block_hash"
    else
      if ! markers_are_valid "$TARGET_AGENTS"; then
        add_conflict "agents_marker_corrupt" "AGENTS.md" "Marker block is missing, duplicated, or out of order"
      else
        current_block_hash="sha256:$(extract_marked_block "$TARGET_AGENTS" | sha256_normalized_stream)"

        if [[ "$current_block_hash" == "$template_block_hash" ]]; then
          add_operation "agents_block" "AGENTS.md" "no_change" "skipped" "block_current"
          agents_state="managed"
          agents_block_hash="$current_block_hash"
        else
          add_operation "agents_block" "AGENTS.md" "replace_block" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "markers_present"

          if [[ "$WRITE" -eq 1 ]]; then
            mkdir -p "$BACKUP_DIR"
            cp "$TARGET_AGENTS" "$BACKUP_DIR/AGENTS.md" || {
              add_error "backup_failed" "AGENTS.md" "Failed to back up AGENTS.md"
              mkdir -p "$META_DIR"
              write_report "$REPORT_PATH"
              exit 1
            }

            replace_marked_block "$TARGET_AGENTS"
          fi

          agents_state="managed"
          agents_block_hash="$template_block_hash"
        fi
      fi
    fi
  fi
fi

if [[ "$WRITE" -eq 1 ]]; then
  mkdir -p "$META_DIR"
fi

# For write mode, compute actual hashes from target state.
if [[ "$WRITE" -eq 1 ]]; then
  if [[ -f "$TARGET_WORKFLOW" ]]; then
    workflow_hash="sha256:$(sha256_file "$TARGET_WORKFLOW")"
    if [[ "$workflow_hash" == "$source_workflow_hash" ]]; then
      workflow_state="managed"
    fi
  fi

  if [[ -f "$TARGET_AGENTS" ]] && markers_are_valid "$TARGET_AGENTS"; then
    agents_state="managed"
    agents_block_hash="sha256:$(extract_marked_block "$TARGET_AGENTS" | sha256_normalized_stream)"
  fi
fi

if [[ "$WRITE" -eq 1 ]]; then
  installed_at="$RUN_TS"
  if [[ -f "$MANIFEST_PATH" ]]; then
    previous_installed_at=$(sed -n 's/^[[:space:]]*"installed_at"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$MANIFEST_PATH" | head -1)
    if [[ -n "$previous_installed_at" ]]; then
      installed_at="$previous_installed_at"
    fi
  fi

  write_manifest "$MANIFEST_PATH" "$installed_at"
  write_report "$REPORT_PATH"
else
  # Dry-run must not modify target repo files.
  write_report "/tmp/just-talk-to-it-last-apply-report.json"
fi

# Human-readable summary
if [[ "$WRITE" -eq 1 ]]; then
  echo "APPLY COMPLETE"
else
  echo "DRY RUN COMPLETE"
fi

echo "Target: $TARGET_ABS"
echo "Mode: $MODE"
echo "Planned: $planned_count"
echo "Changed: $changed_count"
echo "Skipped: $skipped_count"
echo "Conflicts: $conflicts_count"
echo "Errors: $errors_count"

if [[ "$WRITE" -eq 1 ]]; then
  echo "Report: $REPORT_PATH"
  echo "Manifest: $MANIFEST_PATH"
  if [[ -d "$BACKUP_DIR" ]]; then
    echo "Backups: $BACKUP_DIR"
  fi
else
  echo "Report: /tmp/just-talk-to-it-last-apply-report.json"
fi

if [[ "$errors_count" -gt 0 ]]; then
  exit 1
fi

if [[ "$conflicts_count" -gt 0 ]]; then
  exit 2
fi

exit 0
