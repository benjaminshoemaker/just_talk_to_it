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

manifest_mode="augment"
manifest_installed_at=""
manifest_workflow_hash=""
manifest_agents_hash=""

usage() {
  cat <<'USAGE'
Usage:
  scripts/sync.sh --target <path> [--write]

Defaults:
  dry-run unless --write is provided

Examples:
  scripts/sync.sh --target ~/Projects/my-app
  scripts/sync.sh --target ~/Projects/my-app --write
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

json_get() {
  local file="$1"
  local path="$2"
  local default_val="${3:-}"

  if [[ ! -f "$file" ]]; then
    printf '%s' "$default_val"
    return
  fi

  local result=""

  if command -v node >/dev/null 2>&1; then
    result=$(node -e '
      const fs = require("fs");
      const file = process.argv[1];
      const path = process.argv[2];
      try {
        const data = JSON.parse(fs.readFileSync(file, "utf8"));
        let value = data;
        for (const key of path.split(".")) {
          if (value && Object.prototype.hasOwnProperty.call(value, key)) {
            value = value[key];
          } else {
            value = undefined;
            break;
          }
        }
        if (value === undefined || value === null) process.exit(0);
        if (typeof value === "object") process.stdout.write(JSON.stringify(value));
        else process.stdout.write(String(value));
      } catch (_) {}
    ' "$file" "$path" 2>/dev/null) || true
  elif command -v python3 >/dev/null 2>&1; then
    result=$(python3 -c '
import json, sys
file = sys.argv[1]
path = sys.argv[2]
try:
    with open(file, "r", encoding="utf-8") as f:
        data = json.load(f)
    value = data
    for key in path.split("."):
        if isinstance(value, dict) and key in value:
            value = value[key]
        else:
            value = None
            break
    if value is None:
        sys.exit(0)
    if isinstance(value, (dict, list)):
        print(json.dumps(value), end="")
    else:
        print(str(value), end="")
except Exception:
    pass
' "$file" "$path" 2>/dev/null) || true
  else
    printf '%s' "$default_val"
    return
  fi

  if [[ -n "$result" ]]; then
    printf '%s' "$result"
  else
    printf '%s' "$default_val"
  fi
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

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --target)
        TARGET="${2:-}"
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

  cat > "$manifest_path" <<JSON
{
  "schema_version": "1.0",
  "pack_version": "${PACK_VERSION}",
  "installed_at": "${manifest_installed_at}",
  "updated_at": "${RUN_TS}",
  "target_root": "$(json_escape "$TARGET_ABS")",
  "mode": "${manifest_mode}",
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

safe_backup() {
  local src="$1"
  local dest="$2"

  mkdir -p "$(dirname "$dest")"
  cp "$src" "$dest" || {
    add_error "backup_failed" "$src" "Failed to create backup"
    mkdir -p "$META_DIR"
    write_report "$REPORT_PATH"
    exit 1
  }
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
MANIFEST_PATH="$META_DIR/install.json"
REPORT_PATH="$META_DIR/last-sync-report.json"
BACKUP_DIR="$META_DIR/backups/$RUN_TS_FS"

if [[ ! -f "$MANIFEST_PATH" ]]; then
  echo "Manifest missing at $MANIFEST_PATH. Run apply first." >&2
  exit 1
fi

manifest_installed_at=$(json_get "$MANIFEST_PATH" "installed_at" "")
manifest_mode=$(json_get "$MANIFEST_PATH" "mode" "augment")
workflow_state=$(json_get "$MANIFEST_PATH" "managed.workflow_doc.state" "unmanaged")
manifest_workflow_hash=$(json_get "$MANIFEST_PATH" "managed.workflow_doc.hash" "")
agents_state=$(json_get "$MANIFEST_PATH" "managed.agents_block.state" "unmanaged")
manifest_agents_hash=$(json_get "$MANIFEST_PATH" "managed.agents_block.block_hash" "")

if [[ -z "$manifest_installed_at" ]]; then
  manifest_installed_at="$RUN_TS"
fi

workflow_hash="$manifest_workflow_hash"
agents_block_hash="$manifest_agents_hash"

source_workflow_hash="sha256:$(sha256_file "$SOURCE_WORKFLOW")"
template_block_hash="sha256:$(cat "$SOURCE_BLOCK" | sha256_normalized_stream)"

# --- sync workflow doc ---
TARGET_WORKFLOW="$TARGET_ABS/docs/just-talk-to-it-workflow.md"
if [[ "$workflow_state" != "managed" ]]; then
  add_operation "workflow_doc" "docs/just-talk-to-it-workflow.md" "no_change" "skipped" "unmanaged_state"
else
  if [[ -d "$TARGET_WORKFLOW" ]]; then
    add_conflict "path_is_directory" "docs/just-talk-to-it-workflow.md" "Expected file but found directory"
  elif [[ ! -f "$TARGET_WORKFLOW" ]]; then
    add_conflict "managed_file_missing" "docs/just-talk-to-it-workflow.md" "Managed file is missing"
  else
    current_workflow_hash="sha256:$(sha256_file "$TARGET_WORKFLOW")"

    if [[ "$current_workflow_hash" != "$manifest_workflow_hash" ]]; then
      add_conflict "local_modified" "docs/just-talk-to-it-workflow.md" "Local changes detected; skipping overwrite"
    else
      if [[ "$current_workflow_hash" == "$source_workflow_hash" ]]; then
        add_operation "workflow_doc" "docs/just-talk-to-it-workflow.md" "no_change" "skipped" "already_current"
        workflow_hash="$current_workflow_hash"
      else
        add_operation "workflow_doc" "docs/just-talk-to-it-workflow.md" "update_file" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "source_changed"

        if [[ "$WRITE" -eq 1 ]]; then
          safe_backup "$TARGET_WORKFLOW" "$BACKUP_DIR/docs/just-talk-to-it-workflow.md"
          cp "$SOURCE_WORKFLOW" "$TARGET_WORKFLOW"
        fi

        workflow_hash="$source_workflow_hash"
      fi
    fi
  fi
fi

# --- sync AGENTS marker block ---
TARGET_AGENTS="$TARGET_ABS/AGENTS.md"
if [[ "$agents_state" != "managed" ]]; then
  add_operation "agents_block" "AGENTS.md" "no_change" "skipped" "unmanaged_state"
else
  if [[ -d "$TARGET_AGENTS" ]]; then
    add_conflict "path_is_directory" "AGENTS.md" "Expected file but found directory"
  elif [[ ! -f "$TARGET_AGENTS" ]]; then
    add_conflict "managed_file_missing" "AGENTS.md" "Managed file is missing"
  else
    if ! markers_are_valid "$TARGET_AGENTS"; then
      add_conflict "agents_marker_corrupt" "AGENTS.md" "Marker block is missing, duplicated, or out of order"
    else
      current_agents_hash="sha256:$(extract_marked_block "$TARGET_AGENTS" | sha256_normalized_stream)"

      if [[ "$current_agents_hash" != "$manifest_agents_hash" ]]; then
        add_conflict "local_modified" "AGENTS.md" "Marker block changed locally; skipping overwrite"
      else
        if [[ "$current_agents_hash" == "$template_block_hash" ]]; then
          add_operation "agents_block" "AGENTS.md" "no_change" "skipped" "already_current"
          agents_block_hash="$current_agents_hash"
        else
          add_operation "agents_block" "AGENTS.md" "replace_block" "$( [[ "$WRITE" -eq 1 ]] && echo "applied" || echo "planned" )" "source_changed"

          if [[ "$WRITE" -eq 1 ]]; then
            safe_backup "$TARGET_AGENTS" "$BACKUP_DIR/AGENTS.md"
            replace_marked_block "$TARGET_AGENTS"
          fi

          agents_block_hash="$template_block_hash"
        fi
      fi
    fi
  fi
fi

if [[ "$WRITE" -eq 1 ]]; then
  mkdir -p "$META_DIR"

  # Recompute hashes from disk for managed items when possible.
  if [[ "$workflow_state" == "managed" && -f "$TARGET_WORKFLOW" && ! -d "$TARGET_WORKFLOW" ]]; then
    workflow_hash="sha256:$(sha256_file "$TARGET_WORKFLOW")"
  fi
  if [[ "$agents_state" == "managed" && -f "$TARGET_AGENTS" ]] && markers_are_valid "$TARGET_AGENTS"; then
    agents_block_hash="sha256:$(extract_marked_block "$TARGET_AGENTS" | sha256_normalized_stream)"
  fi

  write_manifest "$MANIFEST_PATH"
  write_report "$REPORT_PATH"
else
  write_report "/tmp/just-talk-to-it-last-sync-report.json"
fi

if [[ "$WRITE" -eq 1 ]]; then
  echo "SYNC COMPLETE"
else
  echo "DRY RUN COMPLETE"
fi

echo "Target: $TARGET_ABS"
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
  echo "Report: /tmp/just-talk-to-it-last-sync-report.json"
fi

if [[ "$errors_count" -gt 0 ]]; then
  exit 1
fi
if [[ "$conflicts_count" -gt 0 ]]; then
  exit 2
fi

exit 0
