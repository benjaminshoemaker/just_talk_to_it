#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/jtti-lib.sh
source "$SCRIPT_DIR/lib/jtti-lib.sh"

TARGET="."
WRITE=0

RUN_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
RUN_TS_FS="$(date -u +"%Y%m%dT%H%M%SZ")"

usage() {
  cat <<'USAGE'
Usage:
  scripts/refactor-pass.sh [--target <repo>] [--write]

Defaults:
  dry-run/report-only unless --write is provided
USAGE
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
}

run_cmd_capture() {
  local label="$1"
  shift

  echo "### $label"
  echo
  echo '\`\`\`text'
  if "$@" >"$tmp_cmd" 2>&1; then
    sed -n '1,200p' "$tmp_cmd"
    echo
    echo "[exit: 0]"
  else
    rc=$?
    sed -n '1,200p' "$tmp_cmd"
    echo
    echo "[exit: $rc]"
  fi
  echo '\`\`\`'
  echo
}

parse_args "$@"
REPO_ROOT="$(jtti_repo_root "$TARGET")"

large_file_lines="$(jtti_config_get "refactor.large_file_lines" "500" "$REPO_ROOT")"

OUT_DIR="$REPO_ROOT/.just-talk-to-it/refactor/$RUN_TS_FS"
REPORT_PATH="/tmp/just-talk-to-it-last-refactor-report.md"
if [[ "$WRITE" -eq 1 ]]; then
  mkdir -p "$OUT_DIR"
  REPORT_PATH="$OUT_DIR/report.md"
fi

tmp_cmd=$(mktemp)

{
  echo "# Refactor Pass Report"
  echo
  echo "- Repo: $REPO_ROOT"
  echo "- Generated: $RUN_TS"
  echo "- Mode: $( [[ "$WRITE" -eq 1 ]] && echo "write" || echo "report-only" )"
  echo

  echo "## Large Files (>${large_file_lines} lines)"
  echo
  echo '\`\`\`text'
  (
    cd "$REPO_ROOT"
    find . -type f \
      -not -path './.git/*' \
      -not -path './node_modules/*' \
      -not -path './.just-talk-to-it/*' \
      -print0 | while IFS= read -r -d '' f; do
        lines=$(wc -l < "$f" | tr -d ' ')
        if [[ "$lines" -gt "$large_file_lines" ]]; then
          echo "$lines $f"
        fi
      done | sort -nr | sed -n '1,200p'
  )
  echo '\`\`\`'
  echo

  if jtti_command_exists jscpd; then
    run_cmd_capture "Duplication (jscpd)" jscpd --min-lines 8 --reporters console --silent "$REPO_ROOT"
  else
    echo "### Duplication (jscpd)"
    echo
    echo "jscpd not installed; skipping."
    echo
  fi

  if [[ -f "$REPO_ROOT/package.json" ]]; then
    pm=$(jtti_detect_package_manager "$REPO_ROOT")

    if jtti_command_exists knip; then
      run_cmd_capture "Dead code (knip)" bash -c "cd '$REPO_ROOT' && knip"
    else
      echo "### Dead code (knip)"
      echo
      echo "knip not installed; skipping."
      echo
    fi

    if jtti_command_exists npx; then
      run_cmd_capture "ESLint check" bash -c "cd '$REPO_ROOT' && npx eslint ."
    else
      echo "### ESLint check"
      echo
      echo "npx not available; skipping eslint run."
      echo
    fi

    if [[ "$pm" == "npm" && -f "$REPO_ROOT/package-lock.json" ]]; then
      run_cmd_capture "Dependency outdated (npm)" bash -c "cd '$REPO_ROOT' && npm outdated"
    elif [[ "$pm" == "pnpm" ]]; then
      run_cmd_capture "Dependency outdated (pnpm)" bash -c "cd '$REPO_ROOT' && pnpm outdated"
    elif [[ "$pm" == "yarn" ]]; then
      run_cmd_capture "Dependency outdated (yarn)" bash -c "cd '$REPO_ROOT' && yarn outdated"
    else
      echo "### Dependency outdated"
      echo
      echo "No supported package manager lockfile found."
      echo
    fi

    if [[ "$WRITE" -eq 1 ]]; then
      echo "## Write Actions"
      echo
      if [[ "$pm" == "npm" ]]; then
        run_cmd_capture "npm run lint -- --fix" bash -c "cd '$REPO_ROOT' && npm run lint -- --fix"
        run_cmd_capture "npm run lint:fix" bash -c "cd '$REPO_ROOT' && npm run lint:fix"
      elif [[ "$pm" == "pnpm" ]]; then
        run_cmd_capture "pnpm run lint -- --fix" bash -c "cd '$REPO_ROOT' && pnpm run lint -- --fix"
        run_cmd_capture "pnpm run lint:fix" bash -c "cd '$REPO_ROOT' && pnpm run lint:fix"
      elif [[ "$pm" == "yarn" ]]; then
        run_cmd_capture "yarn lint --fix" bash -c "cd '$REPO_ROOT' && yarn lint --fix"
        run_cmd_capture "yarn lint:fix" bash -c "cd '$REPO_ROOT' && yarn lint:fix"
      fi
    fi
  else
    echo "## JS/TS Tooling"
    echo
    echo "No package.json found; skipped knip/eslint/outdated checks."
    echo
  fi

  echo "## Suggested Follow-ups"
  echo
  echo "1. Break down files larger than the threshold where practical."
  echo "2. Address duplicate logic surfaced by jscpd."
  echo "3. Remove dead code and stale exports."
  echo "4. Resolve deprecations and failing lint rules."
  echo "5. Convert recurring fixes into automated checks."
} > "$REPORT_PATH"

rm -f "$tmp_cmd"

if [[ "$WRITE" -eq 1 ]]; then
  echo "REFACTOR PASS COMPLETE"
else
  echo "REFACTOR REPORT GENERATED"
fi

echo "Repo:   $REPO_ROOT"
echo "Report: $REPORT_PATH"

exit 0
