#!/usr/bin/env bash
# One command to run before saying "done". Mirrors the "iOS build and unit
# tests" job in .github/workflows/pr-checks.yml, plus the local script tests.
#
#   scripts/check.sh          script tests + xcodebuild test + proof tests ran
#   scripts/check.sh --fast   script tests + build-for-testing only (no simulator run)
#
# Simulator: picked by scripts/select-simulator.rb, the same as CI.
# Override with CHECK_DESTINATION, e.g.
#   CHECK_DESTINATION='platform=iOS Simulator,name=iPhone 17,OS=26.5' scripts/check.sh
# The Supabase migration suites (CI "db" job) need Docker and are not run here.
set -euo pipefail

cd "$(dirname "$0")/.."

fast=0
for arg in "$@"; do
  case "$arg" in
    --fast) fast=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

PROJECT="IOS RunSmart app.xcodeproj"
SCHEME="IOS RunSmart app"
# build/ is gitignored and local. DerivedData on a file-provider path breaks
# simulator signing (tasks/lessons.md, 2026-11-17).
BUILD_DIR="build"
export COPYFILE_DISABLE=1

step() { printf '\n==> %s\n' "$1"; }
start=$(date +%s)

step "Script tests (python3 -m unittest, scripts/test_*.py)"
python3 -m unittest discover -s scripts -p 'test_*.py'

step "Migration filenames and history (scripts/check_migrations.py)"
migration_args=(--dir supabase/migrations)
# Same history check as CI: shipped migrations must not be edited.
if git rev-parse --verify --quiet origin/main >/dev/null; then
  migration_args+=(--base origin/main)
else
  echo "origin/main not found: skipping the migration history check (CI still runs it)." >&2
fi
python3 scripts/check_migrations.py "${migration_args[@]}"

mkdir -p "$BUILD_DIR/check"

if [ "$fast" -eq 1 ]; then
  step "Build app + tests, no simulator run (xcodebuild build-for-testing)"
  xcodebuild build-for-testing -project "$PROJECT" -scheme "$SCHEME" \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$BUILD_DIR/DerivedData" -quiet
else
  if [ -n "${CHECK_DESTINATION:-}" ]; then
    destination="$CHECK_DESTINATION"
  else
    destination="platform=iOS Simulator,name=$(ruby scripts/select-simulator.rb iphone)"
  fi
  step "Unit tests (xcodebuild test, $destination)"
  # xcodebuild refuses an existing result bundle, so each run gets its own.
  run_dir="$BUILD_DIR/check/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$run_dir"
  log="$run_dir/xcodebuild.log"
  if ! xcodebuild test -project "$PROJECT" -scheme "$SCHEME" \
      -destination "$destination" \
      -derivedDataPath "$BUILD_DIR/DerivedData" \
      -resultBundlePath "$run_dir/test.xcresult" >"$log" 2>&1; then
    grep -E "error:|Failing tests:|TEST FAILED|Executed [0-9]+ tests" "$log" | tail -40 || true
    echo "xcodebuild test failed. Full log: $log" >&2
    exit 1
  fi

  # A launched test host is not proof that tests ran (tasks/lessons.md, 2026-10-25).
  step "Prove tests actually ran (xcresult summary)"
  xcrun xcresulttool get test-results summary --path "$run_dir/test.xcresult" --compact \
    > "$run_dir/summary.json"
  python3 - "$run_dir/summary.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
passed, failed = d.get("passedTests", 0), d.get("failedTests", 0)
print(f"passed={passed} failed={failed} skipped={d.get('skippedTests', 0)}")
sys.exit(0 if passed > 0 and failed == 0 else 1)
PY
fi

printf '\ncheck.sh: all steps passed in %ss\n' "$(( $(date +%s) - start ))"
