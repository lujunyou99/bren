#!/bin/sh
# test_interactive.sh - tests for bren module 8
# Usage: sh test_interactive.sh [path-to-bren]

set -u
BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_interactive: cannot execute '$BREN'" >&2
    exit 2
fi
case "$BREN" in
    /*) ;;
    *) BREN="$(cd "$(dirname "$BREN")" && pwd)/$(basename "$BREN")" ;;
esac

PASS=0
FAIL=0
TMPDIR_T="$(mktemp -d)" || exit 2
trap 'rm -rf "$TMPDIR_T"' EXIT

D="$TMPDIR_T/d"
OUT="$TMPDIR_T/out"
ERR="$TMPDIR_T/err"
ANS="$TMPDIR_T/ans"

reset() { rm -rf "$D"; mkdir -p "$D"; }

run_in_dir() {
    dir="$1"; input="$2"; want_rc="$3"; desc="$4"; shift 4
    [ "$1" = "--" ] && shift
    if [ -n "$input" ]; then
        (cd "$dir" && "$BREN" "$@" <"$input") >"$OUT" 2>"$ERR"
    else
        (cd "$dir" && "$BREN" "$@" </dev/null) >"$OUT" 2>"$ERR"
    fi
    rc=$?
    if [ "$rc" -ne "$want_rc" ]; then
        FAIL=$((FAIL + 1))
        printf 'FAIL %s (rc want %s got %s)\n' "$desc" "$want_rc" "$rc"
        printf '  stderr: %s\n' "$(cat "$ERR")"
        return
    fi
    PASS=$((PASS + 1)); printf 'ok   %s\n' "$desc"
}

expect_file() {
    if [ -e "$1" ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$2"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (missing %s)\n' "$2" "$1"; fi
}

expect_nofile() {
    if [ ! -e "$1" ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$2"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (still exists %s)\n' "$2" "$1"; fi
}

err_has() {
    if grep -qF -- "$2" "$ERR"; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (stderr missing %s)\n' "$1" "$2"
         printf '  stderr: %s\n' "$(cat "$ERR")"; fi
}

echo "== -0 alone stays silent =="
reset
touch "$D/a.txt"
run_in_dir "$D" "" 0 "-0 alone silent" -- -0 .txt .md .
if [ ! -s "$OUT" ]; then PASS=$((PASS + 1)); printf 'ok   -0 alone produces no output\n'
else FAIL=$((FAIL + 1)); printf 'FAIL -0 alone output: %s\n' "$(cat "$OUT")"; fi
expect_file "$D/a.md" "a.md renamed"

echo "== --interactive without -f: no prompt =="
reset
touch "$D/a.txt" "$D/a.md"
run_in_dir "$D" "" 0 "--interactive without -f: no prompt" -- --interactive .txt .md .
expect_file "$D/a-1.md" "auto-numbered, no overwrite"
expect_file "$D/a.md" "a.md untouched"
if [ ! -s "$ERR" ]; then PASS=$((PASS + 1)); printf 'ok   no prompt written\n'
else FAIL=$((FAIL + 1)); printf 'FAIL prompt written: %s\n' "$(cat "$ERR")"; fi

echo "== --interactive + -f, answer n: skip =="
reset
touch "$D/a.txt" "$D/a.md"
printf 'n\n' >"$ANS"
run_in_dir "$D" "$ANS" 0 "answer n: skip file" -- --interactive -f .txt .md .
expect_file "$D/a.txt" "a.txt still exists"
expect_file "$D/a.md" "a.md untouched"
err_has "prompt shown on stderr" "overwrite"

echo "== --interactive + -f, answer y: overwrite =="
reset
touch "$D/a.txt" "$D/a.md"
printf 'y\n' >"$ANS"
run_in_dir "$D" "$ANS" 0 "answer y: overwrite" -- --interactive -f .txt .md .
expect_file "$D/a.md" "a.md exists"
expect_nofile "$D/a.txt" "a.txt gone"
err_has "prompt shown on stderr" "overwrite"

echo "== --interactive + -f, target absent: no prompt =="
reset
touch "$D/a.txt"
printf 'n\n' >"$ANS"
run_in_dir "$D" "$ANS" 0 "no target: no prompt" -- --interactive -f .txt .md .
expect_file "$D/a.md" "a.md renamed without prompt"
if [ ! -s "$ERR" ]; then PASS=$((PASS + 1)); printf 'ok   no prompt when target absent\n'
else FAIL=$((FAIL + 1)); printf 'FAIL prompt when absent: %s\n' "$(cat "$ERR")"; fi

echo "== -n + -f + --interactive: no prompt =="
reset
touch "$D/a.txt" "$D/a.md"
printf 'n\n' >"$ANS"
run_in_dir "$D" "$ANS" 0 "dry-run no prompt" -- -n -f --interactive .txt .md .
expect_file "$D/a.txt" "a.txt untouched in dry-run"
if grep -qF "a.md" "$OUT"; then PASS=$((PASS + 1)); printf 'ok   dry-run printed a.md\n'
else FAIL=$((FAIL + 1)); printf 'FAIL dry-run output: %s\n' "$(cat "$OUT")"; fi
if [ ! -s "$ERR" ]; then PASS=$((PASS + 1)); printf 'ok   dry-run no prompt\n'
else FAIL=$((FAIL + 1)); printf 'FAIL dry-run prompt: %s\n' "$(cat "$ERR")"; fi

echo "== rejected target stays reserved for batch =="
reset
touch "$D/a.TXT" "$D/a.txt" "$D/a.md"
printf 'n\n' >"$ANS"
run_in_dir "$D" "$ANS" 0 "reject first, second auto-numbers" -- -i -f --interactive .txt .md .
# Sorted order: a.TXT, a.md, a.txt
# a.TXT -> a.md: prompt n, skipped; reservation kept
# a.txt -> a.md in reserved, auto-number to a-1.md (no prompt)
expect_file "$D/a.md" "a.md untouched"
expect_file "$D/a-1.md" "a-1.md created by auto-number"
expect_file "$D/a.TXT" "a.TXT still exists"
expect_nofile "$D/a.txt" "a.txt renamed to a-1.md"

echo "== --interactive with --stdin rejected =="
reset
touch "$D/a.txt"
run_in_dir "$D" "" 2 "--interactive + --stdin: usage error" -- --interactive --stdin .txt .md
run_in_dir "$D" "" 2 "--interactive + --null: usage error" -- --interactive --null .txt .md

echo "== -i boundary: new suffix preserves case =="
reset
touch "$D/a.TXT"
run_in_dir "$D" "" 0 "-i .TXT .Md -> a.Md" -- -i .TXT .Md .
expect_file "$D/a.Md" "a.Md created with user case"

echo "== -i: source equals target skipped =="
reset
touch "$D/a.txt"
run_in_dir "$D" "" 0 "-i .TXT .txt: source==target skipped" -- -i .TXT .txt .
expect_file "$D/a.txt" "a.txt untouched"
if [ ! -s "$OUT" ]; then PASS=$((PASS + 1)); printf 'ok   no output for no-op\n'
else FAIL=$((FAIL + 1)); printf 'FAIL no-op output: %s\n' "$(cat "$OUT")"; fi

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
