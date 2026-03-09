#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/jtti-lib.sh
source "$SCRIPT_DIR/lib/jtti-lib.sh"

TARGET="."
STRICTNESS=""

usage() {
  cat <<'USAGE'
Usage:
  scripts/docs-list.sh [--target <repo>] [--strictness warning|error|off]

Defaults:
  --target .
  --strictness from config docs.strictness, else warning
USAGE
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --target)
        TARGET="${2:-}"
        shift 2
        ;;
      --strictness)
        STRICTNESS="${2:-}"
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

parse_frontmatter() {
  local file="$1"
  awk '
    BEGIN {
      summary = ""
      read_when = ""
      in_fm = 0
      fm_done = 0
      rw = 0
      first = 1
    }
    {
      if (first) {
        first = 0
        if ($0 == "---") {
          in_fm = 1
          next
        } else {
          print "__NO_FM__\t\t"
          exit
        }
      }

      if (in_fm) {
        if ($0 == "---") {
          in_fm = 0
          fm_done = 1
          next
        }

        if ($0 ~ /^summary:[[:space:]]*/) {
          sub(/^summary:[[:space:]]*/, "", $0)
          gsub(/^"|"$/, "", $0)
          gsub(/^\047|\047$/, "", $0)
          summary = $0
          rw = 0
          next
        }

        if ($0 ~ /^read_when:[[:space:]]*$/) {
          rw = 1
          next
        }

        if (rw && $0 ~ /^[[:space:]]*-[[:space:]]+/) {
          line = $0
          sub(/^[[:space:]]*-[[:space:]]+/, "", line)
          gsub(/^"|"$/, "", line)
          gsub(/^\047|\047$/, "", line)
          if (read_when == "") read_when = line
          else read_when = read_when "; " line
          next
        }

        if ($0 !~ /^[[:space:]]*$/) {
          rw = 0
        }
      }
    }
    END {
      if (!fm_done) {
        print "__BAD_FM__\t\t"
      } else {
        print "OK\t" summary "\t" read_when
      }
    }
  ' "$file"
}

parse_args "$@"
REPO_ROOT="$(jtti_repo_root "$TARGET")"
DOCS_DIR="$REPO_ROOT/docs"

if [[ ! -d "$DOCS_DIR" ]]; then
  echo "No docs directory found at $DOCS_DIR"
  exit 0
fi

if [[ -z "$STRICTNESS" ]]; then
  STRICTNESS="$(jtti_config_get "docs.strictness" "warning" "$REPO_ROOT")"
fi

if [[ "$STRICTNESS" != "warning" && "$STRICTNESS" != "error" && "$STRICTNESS" != "off" ]]; then
  echo "Invalid strictness '$STRICTNESS' (expected warning|error|off)" >&2
  exit 1
fi

exclude_dirs_csv="$(jtti_config_get "docs.exclude_dirs_csv" "archive,research" "$REPO_ROOT")"
IFS=',' read -r -a exclude_dirs <<< "$exclude_dirs_csv"

jtti_note "Listing docs for $REPO_ROOT"

warnings=0
count=0

while IFS= read -r rel_path; do
  [[ -z "$rel_path" ]] && continue

  skip=0
  for d in "${exclude_dirs[@]}"; do
    [[ -z "$d" ]] && continue
    if [[ "$rel_path" == "$d/"* ]]; then
      skip=1
      break
    fi
  done
  [[ "$skip" -eq 1 ]] && continue

  full_path="$DOCS_DIR/$rel_path"
  [[ -f "$full_path" ]] || continue

  result=$(parse_frontmatter "$full_path")
  status=$(printf '%s' "$result" | cut -f1)
  summary=$(printf '%s' "$result" | cut -f2)
  read_when=$(printf '%s' "$result" | cut -f3)

  if [[ "$status" == "OK" ]]; then
    if [[ -n "$summary" ]]; then
      echo "$rel_path - $summary"
    else
      echo "$rel_path - [summary missing]"
      warnings=$((warnings + 1))
    fi

    if [[ -n "$read_when" ]]; then
      echo "  Read when: $read_when"
    fi
  elif [[ "$status" == "__NO_FM__" ]]; then
    echo "$rel_path - [missing front matter]"
    warnings=$((warnings + 1))
  else
    echo "$rel_path - [invalid front matter]"
    warnings=$((warnings + 1))
  fi

  count=$((count + 1))
done < <(
  cd "$DOCS_DIR"
  find . -type f -name '*.md' | sed 's|^./||' | sort
)

if [[ "$count" -eq 0 ]]; then
  echo "No markdown docs found under $DOCS_DIR"
fi

echo
echo "Summary: $count docs, $warnings warnings (strictness=$STRICTNESS)"

if [[ "$STRICTNESS" == "error" && "$warnings" -gt 0 ]]; then
  exit 2
fi

exit 0
