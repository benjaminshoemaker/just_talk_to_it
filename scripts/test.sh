#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPLY="$ROOT_DIR/scripts/apply.sh"
SYNC="$ROOT_DIR/scripts/sync.sh"
DOCS_LIST="$ROOT_DIR/scripts/docs-list.sh"
ATOMIC_COMMIT="$ROOT_DIR/scripts/atomic-commit.sh"
ESCALATE="$ROOT_DIR/scripts/escalate.sh"
REFACTOR_PASS="$ROOT_DIR/scripts/refactor-pass.sh"
PARALLEL_START="$ROOT_DIR/scripts/parallel-start.sh"
PROPAGATE="$ROOT_DIR/scripts/propagate-pattern.sh"

pass() {
  echo "[PASS] $1"
}

fail() {
  echo "[FAIL] $1" >&2
  exit 1
}

init_git_repo() {
  local dir="$1"
  (
    cd "$dir"
    git init >/dev/null
    git config user.email "jtti-tests@example.com"
    git config user.name "JTTI Tests"
  )
}

new_repo() {
  local dir
  dir=$(mktemp -d)
  init_git_repo "$dir"
  (
    cd "$dir"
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

assert_not_contains() {
  local path="$1"
  local pattern="$2"
  if grep -qF "$pattern" "$path"; then
    fail "Did not expect '$pattern' in $path"
  fi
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

# Test 8: docs-list strictness warning/error behavior
repo6=$(new_repo)
mkdir -p "$repo6/docs"
cat > "$repo6/docs/good.md" <<'EOF'
---
summary: Good doc
read_when:
  - you need a canonical reference
---

Body
EOF
cat > "$repo6/docs/missing-frontmatter.md" <<'EOF'
# Missing Front Matter
EOF

"$DOCS_LIST" --target "$repo6" --strictness warning >/tmp/jtti-test8a.log
assert_contains "/tmp/jtti-test8a.log" "Summary: 2 docs, 1 warnings"
set +e
"$DOCS_LIST" --target "$repo6" --strictness error >/tmp/jtti-test8b.log
ec=$?
set -e
assert_exit 2 "$ec"
pass "docs-list strictness modes behave correctly"

# Test 9: atomic-commit stages/commits only selected paths
repo7=$(new_repo)
(
  cd "$repo7"
  printf 'line a\n' > a.txt
  printf 'line b\n' > b.txt
  git add a.txt b.txt
  git commit -m "add a and b" >/dev/null
  printf 'line a changed\n' > a.txt
  printf 'line b changed\n' > b.txt
)

"$ATOMIC_COMMIT" --repo "$repo7" --message "dry run" --path a.txt --dry-run >/tmp/jtti-test9a.log
if [[ -n "$(git -C "$repo7" diff --cached --name-only)" ]]; then
  fail "atomic-commit dry-run should not stage anything"
fi

"$ATOMIC_COMMIT" --repo "$repo7" --path a.txt --no-commit >/tmp/jtti-test9b.log
staged_paths=$(git -C "$repo7" diff --cached --name-only)
[[ "$staged_paths" == "a.txt" ]] || fail "Expected staged path to be a.txt, got: $staged_paths"
git -C "$repo7" reset -- a.txt >/dev/null

"$ATOMIC_COMMIT" --repo "$repo7" --message "atomic a only" --path a.txt >/tmp/jtti-test9c.log
assert_contains "/tmp/jtti-test9c.log" "Created commit"
last_commit_files=$(git -C "$repo7" show --name-only --pretty=format: HEAD | sed '/^$/d')
echo "$last_commit_files" | grep -qx "a.txt" || fail "Expected commit to contain only a.txt"
assert_not_contains <(echo "$last_commit_files") "b.txt"
pass "atomic-commit scopes to selected paths"

# Test 10: escalate redacts sensitive paths and writes bundle in write mode
repo8=$(new_repo)
mkdir -p "$repo8/src"
printf 'const value = 1;\n' > "$repo8/src/main.ts"
printf 'API_KEY=supersecret\n' > "$repo8/.env"

"$ESCALATE" --target "$repo8" --title "Escalation Test" --problem "Need deeper analysis" --file src/main.ts --file .env >/tmp/jtti-test10a.log
assert_contains "/tmp/just-talk-to-it-last-escalate-report.json" '"files_included": 1'
assert_contains "/tmp/just-talk-to-it-last-escalate-report.json" '"files_skipped_sensitive": 1'

"$ESCALATE" --target "$repo8" --title "Escalation Test" --problem "Need deeper analysis" --file src/main.ts --file .env --write >/tmp/jtti-test10b.log
escalation_bundle=$(find "$repo8/.just-talk-to-it/escalations" -type f -name bundle.md | sort | tail -n1)
assert_file_exists "$escalation_bundle"
assert_contains "$escalation_bundle" "src/main.ts"
assert_not_contains "$escalation_bundle" "### .env"
pass "escalate handles sensitive files and write mode"

# Test 11: refactor-pass produces report in dry-run and write mode
repo9=$(new_repo)
"$REFACTOR_PASS" --target "$repo9" >/tmp/jtti-test11a.log
assert_file_exists "/tmp/just-talk-to-it-last-refactor-report.md"
assert_contains "/tmp/just-talk-to-it-last-refactor-report.md" "# Refactor Pass Report"

"$REFACTOR_PASS" --target "$repo9" --write >/tmp/jtti-test11b.log
refactor_report=$(find "$repo9/.just-talk-to-it/refactor" -type f -name report.md | sort | tail -n1)
assert_file_exists "$refactor_report"
assert_contains "$refactor_report" "# Refactor Pass Report"
pass "refactor-pass writes expected reports"

# Test 12: parallel-start creates plan file
repo10=$(new_repo)
"$PARALLEL_START" --target "$repo10" --sessions 2 >/tmp/jtti-test12.log
parallel_plan=$(find "$repo10/.just-talk-to-it/parallel" -type f -name plan.md | sort | tail -n1)
assert_file_exists "$parallel_plan"
assert_contains "$parallel_plan" "Sessions: 2"
pass "parallel-start generates session plan"

# Test 13: propagate-pattern plan + guarded write behavior
search_root=$(mktemp -d)
repo11="$search_root/repo-match"
repo12="$search_root/repo-nomatch"
mkdir -p "$repo11" "$repo12"
init_git_repo "$repo11"
init_git_repo "$repo12"
(
  cd "$repo11"
  printf '# Notes\nOld Pattern\n' > notes.md
  git add notes.md
  git commit -m "init repo11" >/dev/null
)
(
  cd "$repo12"
  printf '# Notes\nNo matching pattern\n' > notes.md
  git add notes.md
  git commit -m "init repo12" >/dev/null
)

"$PROPAGATE" --search-text "Old Pattern" --replace-text "New Pattern" --search-root "$search_root" --max-depth 3 --file-glob "*.md" >/tmp/jtti-test13a.log
prop_report=$(awk '/^Report:/ {print $2}' /tmp/jtti-test13a.log | tail -n1)
assert_file_exists "$prop_report"
assert_contains "$prop_report" '"matched_repos": 1'

printf 'dirty\n' > "$repo11/dirty.txt"
set +e
"$PROPAGATE" --search-text "Old Pattern" --replace-text "New Pattern" --search-root "$search_root" --max-depth 3 --file-glob "*.md" --write >/tmp/jtti-test13b.log
ec=$?
set -e
assert_exit 2 "$ec"

"$PROPAGATE" --search-text "Old Pattern" --replace-text "New Pattern" --search-root "$search_root" --max-depth 3 --file-glob "*.md" --write --include-dirty >/tmp/jtti-test13c.log
assert_contains "$repo11/notes.md" "New Pattern"
assert_not_contains "$repo11/notes.md" "Old Pattern"
pass "propagate-pattern supports plan mode and guarded write mode"

# Test 14: propagate-pattern expands tilde search roots
tilde_root="$HOME/.jtti-tilde-root-$$"
mkdir -p "$tilde_root/repo-tilde"
init_git_repo "$tilde_root/repo-tilde"
(
  cd "$tilde_root/repo-tilde"
  printf 'Old Pattern\n' > tilde.md
  git add tilde.md
  git commit -m "init tilde repo" >/dev/null
)

"$PROPAGATE" --search-text "Old Pattern" --replace-text "New Pattern" --search-root "~/.jtti-tilde-root-$$" --max-depth 3 --file-glob "*.md" >/tmp/jtti-test14.log
tilde_report=$(awk '/^Report:/ {print $2}' /tmp/jtti-test14.log | tail -n1)
assert_file_exists "$tilde_report"
assert_contains "$tilde_report" '"matched_repos": 1'
rm -rf "$tilde_root"
pass "propagate-pattern expands ~ search roots"

echo "All tests passed"
