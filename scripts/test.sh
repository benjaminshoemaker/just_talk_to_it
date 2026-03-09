#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPLY="$ROOT_DIR/scripts/apply.sh"
SYNC="$ROOT_DIR/scripts/sync.sh"

pass() {
  echo "[PASS] $1"
}

fail() {
  echo "[FAIL] $1" >&2
  exit 1
}

new_repo() {
  local dir
  dir=$(mktemp -d)
  (
    cd "$dir"
    git init >/dev/null
    printf '# Demo\n' > README.md
    git add .
    git commit -m init >/dev/null
  )
  printf '%s' "$dir"
}

assert_file_exists() {
  local path="$1"
  [[ -f "$path" ]] || fail "Expected file: $path"
}

assert_contains() {
  local path="$1"
  local pattern="$2"
  grep -qF "$pattern" "$path" || fail "Expected '$pattern' in $path"
}

assert_not_exists() {
  local path="$1"
  [[ ! -e "$path" ]] || fail "Expected missing path: $path"
}

assert_exit() {
  local expected="$1"
  local actual="$2"
  [[ "$expected" == "$actual" ]] || fail "Expected exit $expected, got $actual"
}

# Test 1: apply dry-run does not mutate target
repo1=$(new_repo)
"$APPLY" --target "$repo1" --mode augment >/tmp/jtti-test1.log
assert_not_exists "$repo1/AGENTS.md"
assert_not_exists "$repo1/docs/just-talk-to-it-workflow.md"
pass "apply dry-run is non-destructive"

# Test 2: apply write creates managed files and manifest
repo2=$(new_repo)
"$APPLY" --target "$repo2" --mode augment --write >/tmp/jtti-test2.log
assert_file_exists "$repo2/AGENTS.md"
assert_file_exists "$repo2/docs/just-talk-to-it-workflow.md"
assert_file_exists "$repo2/.just-talk-to-it/install.json"
assert_file_exists "$repo2/.just-talk-to-it/last-apply-report.json"
assert_contains "$repo2/AGENTS.md" "<!-- BEGIN JUST_TALK_TO_IT -->"
pass "apply write installs managed files"

# Test 3: apply write is idempotent
"$APPLY" --target "$repo2" --mode augment --write >/tmp/jtti-test3.log
assert_contains "$repo2/.just-talk-to-it/last-apply-report.json" '"skipped": 2'
pass "apply write is idempotent"

# Test 4: sync dry-run no-op after install
"$SYNC" --target "$repo2" >/tmp/jtti-test4.log
assert_contains "/tmp/just-talk-to-it-last-sync-report.json" '"conflicts": 0'
pass "sync dry-run no-op works"

# Test 5: sync write detects local modification conflict
repo3=$(new_repo)
"$APPLY" --target "$repo3" --mode augment --write >/dev/null
echo "local edit" >> "$repo3/docs/just-talk-to-it-workflow.md"
set +e
"$SYNC" --target "$repo3" --write >/tmp/jtti-test5.log
ec=$?
set -e
assert_exit 2 "$ec"
assert_contains "$repo3/.just-talk-to-it/last-sync-report.json" '"code":"local_modified"'
pass "sync conflict detection for local modification"

# Test 6: sync write updates stale managed file when manifest hash matches
repo4=$(new_repo)
"$APPLY" --target "$repo4" --mode augment --write >/dev/null
# Simulate older managed content while preserving managed status by updating manifest hash.
perl -0pi -e 's/Do Not Over-Engineer/Do Not Over-Engineer\n\n- temporary stale line for sync test./' "$repo4/docs/just-talk-to-it-workflow.md"
old_hash=$(shasum -a 256 "$repo4/docs/just-talk-to-it-workflow.md" | awk '{print $1}')
perl -0pi -e 's/"workflow_doc":\s*\{\s*"path":\s*"docs\/just-talk-to-it-workflow.md",\s*"state":\s*"managed",\s*"hash":\s*"sha256:[^"]+"/"workflow_doc": {\n      "path": "docs\/just-talk-to-it-workflow.md",\n      "state": "managed",\n      "hash": "sha256:'"$old_hash"'"/' "$repo4/.just-talk-to-it/install.json"
"$SYNC" --target "$repo4" --write >/tmp/jtti-test6.log
if grep -q "temporary stale line for sync test" "$repo4/docs/just-talk-to-it-workflow.md"; then
  fail "sync should have restored workflow doc from source"
fi
pass "sync updates stale managed file"

# Test 7: sync without manifest fails with exit 1
repo5=$(new_repo)
set +e
"$SYNC" --target "$repo5" --write >/tmp/jtti-test7.log 2>&1
ec=$?
set -e
assert_exit 1 "$ec"
assert_contains "/tmp/jtti-test7.log" "Manifest missing"
pass "sync without manifest fails clearly"

echo "All tests passed"
