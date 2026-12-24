#!/bin/sh
# test_parse.sh - tests for bren module 1 (argument parsing only)
# Usage: sh test_parse.sh [path-to-bren]
# Exit: 0 if all tests pass, 1 if any test fails.

set -u

BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_parse: cannot execute '$BREN'" >&2
    exit 2
fi

PASS=0
FAIL=0
TMPDIR_T="$(mktemp -d)" || exit 2
trap 'rm -rf "$TMPDIR_T"' EXIT

OUT="$TMPDIR_T/out"
ERR="$TMPDIR_T/err"

# run <expected_exit> <description> -- <args...>
run() {
    want_rc="$1"
    desc="$2"
    shift 2
    [ "$1" = "--" ] && shift

    "$BREN" "$@" >"$OUT" 2>"$ERR"
    rc=$?

    if [ "$rc" -eq "$want_rc" ]; then
        PASS=$((PASS + 1))
        printf 'ok   %s\n' "$desc"
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL %s (want rc=%s, got rc=%s)\n' "$desc" "$want_rc" "$rc"
        printf '     stderr: %s\n' "$(cat "$ERR")"
    fi
}

# assert_stdout_has <description> <needle>
assert_stdout_has() {
    desc="$1"; needle="$2"
    if grep -q -- "$needle" "$OUT"; then
        PASS=$((PASS + 1))
        printf 'ok   %s\n' "$desc"
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL %s (stdout missing: %s)\n' "$desc" "$needle"
    fi
}

# assert_stdout_empty <description>
assert_stdout_empty() {
    desc="$1"
    if [ -s "$OUT" ]; then
        FAIL=$((FAIL + 1))
        printf 'FAIL %s (stdout not empty: %s)\n' "$desc" "$(cat "$OUT")"
    else
        PASS=$((PASS + 1))
        printf 'ok   %s\n' "$desc"
    fi
}

# assert_stderr_nonempty <description>
assert_stderr_nonempty() {
    desc="$1"
    if [ -s "$ERR" ]; then
        PASS=$((PASS + 1))
        printf 'ok   %s\n' "$desc"
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL %s (stderr empty)\n' "$desc"
    fi
}

echo "== help and version =="
run 0 "--help exits 0" -- --help
assert_stdout_has "--help prints Usage" "Usage: bren"
run 0 "-h exits 0" -- -h
assert_stdout_has "-h prints Usage" "Usage: bren"
run 0 "--version exits 0" -- --version
assert_stdout_has "--version prints name" "bren"

echo "== usage errors =="
run 2 "no args exits 2" --
assert_stderr_nonempty "no args writes stderr"
assert_stdout_empty "no args keeps stdout empty"

run 2 "one suffix only" -- .txt
run 2 "suffix without leading dot (old)" -- txt .md
run 2 "suffix without leading dot (new)" -- .txt md
run 2 "identical suffixes" -- .txt .txt
run 2 "old suffix is only dot" -- . .md
run 2 "new suffix is only dot" -- .txt .
run 2 "unknown long option" -- --bogus .txt .md
run 2 "unknown short option" -- -Z .txt .md
assert_stderr_nonempty "unknown option writes stderr"
assert_stdout_empty "unknown option keeps stdout empty"

echo "== input source conflicts =="
run 2 "--stdin and --null mutually exclusive" -- --stdin --null .txt .md
run 2 "--stdin with directory arg" -- --stdin .txt .md somedir
run 2 "--null with directory arg" -- --null .txt .md somedir
run 2 "-r with --stdin" -- -r --stdin .txt .md
run 2 "-r with --null" -- -r --null .txt .md

echo "== accepted forms (module 1: parsing only, no rename) =="
run 0 "plain suffixes" -- .txt .md
run 0 "suffixes with -- terminator" -- -- .txt .md
run 0 "short option cluster -rnv" -- -rnv .txt .md
run 0 "long options" -- --recursive --dry-run --verbose --force .txt .md
run 0 "-i ignore-case" -- -i .txt .md
run 0 "-a hidden" -- -a .txt .md
run 0 "-0 print0" -- -0 .txt .md
run 0 "-L follow-link" -- -L .txt .md
run 0 "--interactive" -- --interactive .txt .md
run 0 "directory argument accepted" -- .txt .md .
run 0 "multiple directory arguments" -- .txt .md . .

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
