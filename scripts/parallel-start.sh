#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/jtti-lib.sh
source "$SCRIPT_DIR/lib/jtti-lib.sh"

TARGET="."
SESSIONS=""
USE_TMUX=0
NAME_PREFIX="jtti"

RUN_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
RUN_TS_FS="$(date -u +"%Y%m%dT%H%M%SZ")"

usage() {
  cat <<'USAGE'
Usage:
  scripts/parallel-start.sh [--target <repo>] [--sessions N] [--tmux] [--name-prefix <prefix>]

Defaults:
  --target .
  --sessions from config parallel.default_sessions, else 3
  --tmux off unless --tmux is provided
USAGE
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --target)
        TARGET="${2:-}"
        shift 2
        ;;
      --sessions)
        SESSIONS="${2:-}"
        shift 2
        ;;
      --tmux)
        USE_TMUX=1
        shift
        ;;
      --name-prefix)
        NAME_PREFIX="${2:-}"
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

parse_args "$@"
REPO_ROOT="$(jtti_repo_root "$TARGET")"

if [[ -z "$SESSIONS" ]]; then
  SESSIONS="$(jtti_config_get "parallel.default_sessions" "3" "$REPO_ROOT")"
fi

if [[ "$SESSIONS" -lt 1 ]]; then
  echo "--sessions must be >= 1" >&2
  exit 1
fi

PLAN_DIR="$REPO_ROOT/.just-talk-to-it/parallel/$RUN_TS_FS"
PLAN_PATH="$PLAN_DIR/plan.md"
mkdir -p "$PLAN_DIR"

{
  echo "# Parallel Work Plan"
  echo
  echo "- Repo: $REPO_ROOT"
  echo "- Generated: $RUN_TS"
  echo "- Sessions: $SESSIONS"
  echo "- Mode: same-folder multi-session"
  echo
  echo "## Session Protocol"
  echo
  echo "1. Keep each session scoped to one task/bomb radius."
  echo "2. Ask for recommendation before edits on non-trivial tasks."
  echo "3. Interrupt long runs and request status updates."
  echo "4. Use path-scoped atomic commits."
  echo "5. Avoid overlapping files across active sessions where possible."
  echo
  echo "## Suggested Session Prompts"
  echo
  for i in $(seq 1 "$SESSIONS"); do
    echo "### Session $i"
    echo
    echo "- \`Give me 2-3 options with tradeoffs, include a recommendation, then wait.\`"
    echo "- \`Estimate blast radius, then implement in small reversible steps.\`"
    echo "- \`Status updates every 10-15 minutes: done/pending/blockers.\`"
    echo
  done

  echo "## tmux"
  echo
  echo "If started with --tmux, attach with:"
  echo
  echo '\`\`\`bash'
  echo "tmux attach -t ${NAME_PREFIX}-$(basename "$REPO_ROOT")-$RUN_TS_FS"
  echo '\`\`\`'
} > "$PLAN_PATH"

if [[ "$USE_TMUX" -eq 1 ]]; then
  if ! jtti_command_exists tmux; then
    echo "tmux not installed; plan file generated but no session created" >&2
    echo "Plan: $PLAN_PATH"
    exit 2
  fi

  session_name="${NAME_PREFIX}-$(basename "$REPO_ROOT")-$RUN_TS_FS"
  tmux new-session -d -s "$session_name" -c "$REPO_ROOT" -n "s1"
  if [[ "$SESSIONS" -gt 1 ]]; then
    for i in $(seq 2 "$SESSIONS"); do
      tmux new-window -t "$session_name" -n "s$i" -c "$REPO_ROOT"
    done
  fi

  echo "PARALLEL SESSION STARTED"
  echo "Session: $session_name"
  echo "Attach:  tmux attach -t $session_name"
  echo "Plan:    $PLAN_PATH"
else
  echo "PARALLEL PLAN GENERATED"
  echo "Plan: $PLAN_PATH"
fi

exit 0
