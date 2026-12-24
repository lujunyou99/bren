#!/bin/sh
# test_walk.sh - tests for bren module 5: recursion, hidden, symlinks, order
# Usage: sh test_walk.sh [path-to-bren]

set -u
BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_walk: cannot execute '$BREN'" >&2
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
    if [ ! -e "$1" ] && [ ! -L "$1" ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$2"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (still exists %s)\n' "$2" "$1"; fi
}

echo "== default not recursive =="
reset
mkdir -p "$D/sub"
touch "$D/a.txt" "$D/sub/b.txt"
run_in "$D" 0 "no -r: only top level" -- .txt .md .
expect_file "$D/a.md" "top a.md renamed"
expect_nofile "$D/sub/b.md" "sub b.md untouched"

echo "== -r recurses =="
reset
mkdir -p "$D/sub"
touch "$D/a.txt" "$D/sub/b.txt"
run_in "$D" 0 "-r: recurse" -- -r .txt .md .
expect_file "$D/a.md" "top a.md renamed"
expect_file "$D/sub/b.md" "sub b.md renamed"

echo "== hidden files =="
reset
touch "$D/.hidden.txt" "$D/a.txt"
run_in "$D" 0 "default skips hidden" -- .txt .md .
expect_nofile "$D/.hidden.md" "hidden untouched"
expect_file "$D/a.md" "a.md renamed"

reset
touch "$D/.hidden.txt"
run_in "$D" 0 "-a processes hidden" -- -a .txt .md .
expect_file "$D/.hidden.md" "hidden renamed with -a"

echo "== hidden directories =="
reset
mkdir -p "$D/.sub"
touch "$D/.sub/b.txt"
run_in "$D" 0 "default skips hidden dir with -r" -- -r .txt .md .
expect_nofile "$D/.sub/b.md" "hidden dir not entered"

reset
mkdir -p "$D/.sub"
touch "$D/.sub/b.txt"
run_in "$D" 0 "-a -r enters hidden dir" -- -a -r .txt .md .
expect_file "$D/.sub/b.md" "hidden dir entered with -a"

echo "== symlink file (target uses non-matching suffix) =="
reset
touch "$D/real.dat"
ln -s real.dat "$D/a.txt"
run_in "$D" 0 "default skips symlink file" -- .txt .md .
expect_file "$D/real.dat" "real.dat untouched"
expect_nofile "$D/a.md" "symlink not renamed"
if [ -L "$D/a.txt" ]; then PASS=$((PASS + 1)); printf 'ok   symlink still named a.txt\n'
else FAIL=$((FAIL + 1)); printf 'FAIL symlink still named a.txt\n'; fi

reset
touch "$D/real.dat"
ln -s real.dat "$D/a.txt"
run_in "$D" 0 "-L renames symlink itself" -- -L .txt .md .
expect_file "$D/real.dat" "target real.dat untouched"
if [ -L "$D/a.md" ]; then PASS=$((PASS + 1)); printf 'ok   symlink renamed to a.md\n'
else FAIL=$((FAIL + 1)); printf 'FAIL symlink renamed to a.md\n'; fi
expect_nofile "$D/a.txt" "old symlink name gone"

echo "== symlink directory not followed with -r =="
reset
mkdir -p "$TMPDIR_T/ext"
touch "$TMPDIR_T/ext/a.txt"
ln -s "$TMPDIR_T/ext" "$D/linkdir"
run_in "$D" 0 "-r does not follow symlink dir" -- -r .txt .md .
expect_nofile "$TMPDIR_T/ext/a.md" "ext/a.txt not processed via linkdir"

echo "== deterministic byte order =="
reset
touch "$D/c.txt" "$D/a.txt" "$D/b.txt"
run_in "$D" 0 "-n sorted output" -- -n .txt .md .
if [ "$(cat "$OUT")" = "$(printf './a.md\n./b.md\n./c.md')" ]; then
    PASS=$((PASS + 1)); printf 'ok   output sorted a,b,c with ./ prefix\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL sorted output got: %s\n' "$(cat "$OUT")"
fi

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
