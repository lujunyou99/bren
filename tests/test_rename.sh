#!/bin/sh
# test_rename.sh - tests for bren module 4 (actual renames)
# Usage: sh test_rename.sh [path-to-bren]

set -u
BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_rename: cannot execute '$BREN'" >&2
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

reset() { rm -rf "$D"; mkdir -p "$D"; }

run_in() {
    dir="$1"; want_rc="$2"; desc="$3"; shift 3
    [ "$1" = "--" ] && shift
    (cd "$dir" && "$BREN" "$@") >"$OUT" 2>"$ERR"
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

out_has() {
    if grep -qF -- "$2" "$OUT"; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (missing %s)\n' "$1" "$2"; fi
}

out_empty() {
    if [ ! -s "$OUT" ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (out: %s)\n' "$1" "$(cat "$OUT")"; fi
}

echo "== real rename, silent by default =="
reset
touch "$D/a.txt" "$D/b.txt"
run_in "$D" 0 "rename two files silently" -- .txt .md .
expect_file "$D/a.md" "a.md created"
expect_file "$D/b.md" "b.md created"
expect_nofile "$D/a.txt" "a.txt gone"
expect_nofile "$D/b.txt" "b.txt gone"
out_empty "default silent"

echo "== -n does not rename =="
reset
touch "$D/a.txt"
run_in "$D" 0 "-n prints planned, no rename" -- -n .txt .md .
expect_file "$D/a.txt" "a.txt still exists"
expect_nofile "$D/a.md" "a.md not created"
out_has "planned target printed" "a.md"

echo "== -v prints and renames =="
reset
touch "$D/a.txt"
run_in "$D" 0 "-v renames and prints" -- -v .txt .md .
expect_file "$D/a.md" "a.md created"
out_has "-v printed target" "a.md"

echo "== conflict auto-numbering =="
reset
touch "$D/a.txt" "$D/a.md"
run_in "$D" 0 "existing a.md, rename to a-1.md" -- .txt .md .
expect_file "$D/a-1.md" "a-1.md created"
expect_file "$D/a.md" "a.md untouched"
expect_nofile "$D/a.txt" "a.txt gone"

echo "== -f overwrites =="
reset
touch "$D/a.txt" "$D/a.md"
run_in "$D" 0 "-f overwrites a.md" -- -f .txt .md .
expect_file "$D/a.md" "a.md exists"
expect_nofile "$D/a.txt" "a.txt gone"
expect_nofile "$D/a-1.md" "no a-1.md created"

echo "== -0 NUL output =="
reset
touch "$D/a.txt"
(cd "$D" && "$BREN" -n -0 .txt .md .) >"$OUT" 2>"$ERR"
if od -An -c "$OUT" | grep -q '\\0'; then
    PASS=$((PASS + 1)); printf 'ok   -n -0 uses NUL terminator\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL -n -0 no NUL found\n'
fi

echo "== multiple directories =="
reset
mkdir -p "$D/x" "$D/y"
touch "$D/x/a.txt" "$D/y/b.txt"
run_in "$D" 0 "two dirs processed" -- .txt .md x y
expect_file "$D/x/a.md" "x/a.md renamed"
expect_file "$D/y/b.md" "y/b.md renamed"

echo "== missing directory =="
reset
touch "$D/a.txt"
run_in "$D" 1 "missing dir causes exit 1" -- .txt .md nosuchdir
expect_file "$D/a.txt" "a.txt untouched"

echo "== one bad dir, one good dir =="
reset
mkdir -p "$D/good"
touch "$D/good/a.txt"
run_in "$D" 1 "good dir still processed" -- .txt .md nosuchdir good
expect_file "$D/good/a.md" "good/a.md renamed"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
