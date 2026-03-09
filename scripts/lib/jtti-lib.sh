#!/usr/bin/env bash
# Shared utilities for just_talk_to_it scripts.

set -euo pipefail

jtti_json_escape() {
  local s="$1"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

jtti_sha256_file() {
  shasum -a 256 "$1" | awk '{print $1}'
}

jtti_sha256_normalized_stream() {
  sed 's/[[:space:]]\+$//' | shasum -a 256 | awk '{print $1}'
}

jtti_json_get() {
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

jtti_repo_root() {
  local target="${1:-.}"
  git -C "$target" rev-parse --show-toplevel 2>/dev/null || return 1
}

jtti_global_config_path() {
  echo "$HOME/.just-talk-to-it/config.json"
}

jtti_local_config_path() {
  local repo_root="$1"
  echo "$repo_root/.just-talk-to-it/config.json"
}

jtti_config_get() {
  local key="$1"
  local default_val="${2:-}"
  local repo_root="${3:-}"

  local local_file global_file local_val global_val
  local_file=""

  if [[ -n "$repo_root" ]]; then
    local_file="$(jtti_local_config_path "$repo_root")"
    local_val=$(jtti_json_get "$local_file" "$key" "")
    if [[ -n "$local_val" ]]; then
      printf '%s' "$local_val"
      return
    fi
  fi

  global_file="$(jtti_global_config_path)"
  global_val=$(jtti_json_get "$global_file" "$key" "")
  if [[ -n "$global_val" ]]; then
    printf '%s' "$global_val"
    return
  fi

  printf '%s' "$default_val"
}

jtti_config_get_json() {
  # Same as jtti_config_get but intended for array/object JSON blobs.
  jtti_config_get "$@"
}

jtti_joined_json_array() {
  local lines="$1"
  local joined
  joined=$(printf '%s' "$lines" | sed '/^$/d' | paste -sd ',' -)
  if [[ -n "$joined" ]]; then
    printf '[%s]' "$joined"
  else
    printf '[]'
  fi
}

jtti_command_exists() {
  command -v "$1" >/dev/null 2>&1
}

jtti_is_sensitive_path() {
  local rel_path="$1"
  shift
  local extra_substrings=("$@")

  # Always-sensitive patterns.
  case "$rel_path" in
    .env|.env.*|*.pem|*.key|*.p12|*.pfx|*id_rsa*|*id_ed25519*)
      return 0
      ;;
  esac

  local lower
  lower=$(printf '%s' "$rel_path" | tr '[:upper:]' '[:lower:]')
  if [[ "$lower" == *"secret"* || "$lower" == *"token"* || "$lower" == *"credential"* || "$lower" == *"password"* ]]; then
    return 0
  fi

  local s
  for s in "${extra_substrings[@]}"; do
    [[ -z "$s" ]] && continue
    s=$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]')
    if [[ "$lower" == *"$s"* ]]; then
      return 0
    fi
  done

  return 1
}

jtti_detect_package_manager() {
  local repo_root="$1"

  if [[ -f "$repo_root/pnpm-lock.yaml" ]]; then
    echo "pnpm"
  elif [[ -f "$repo_root/yarn.lock" ]]; then
    echo "yarn"
  elif [[ -f "$repo_root/bun.lock" || -f "$repo_root/bun.lockb" ]]; then
    echo "bun"
  else
    echo "npm"
  fi
}

jtti_note() {
  echo "[jtti] $*"
}

jtti_expand_home_path() {
  local p="$1"
  case "$p" in
    "~")
      printf '%s' "$HOME"
      ;;
    "~/"*)
      printf '%s/%s' "$HOME" "${p#\~/}"
      ;;
    *)
      printf '%s' "$p"
      ;;
  esac
}
