#!/bin/sh
# test_stdin.sh - tests for bren module 7: --stdin / --null
# Usage: sh test_stdin.sh [path-to-bren]

set -u
BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_stdin: cannot execute '$BREN'" >&2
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

check() {
    desc="$1"; want="$2"; actual="$3"
    if [ "$want" -eq "$actual" ]; then
        PASS=$((PASS + 1)); printf 'ok   %s\n' "$desc"
    else
        FAIL=$((FAIL + 1)); printf 'FAIL %s (want %s got %s)\n' "$desc" "$want" "$actual"
    fi
}

expect_file() {
    if [ -e "$1" ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$2"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (missing %s)\n' "$2" "$1"; fi
}

expect_nofile() {
    if [ ! -e "$1" ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$2"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (still exists %s)\n' "$2" "$1"; fi
}

echo "== basic --stdin =="
reset
touch "$D/a.txt" "$D/b.txt"
(cd "$D" && printf 'a.txt\nb.txt\n' | "$BREN" --stdin .txt .md) >"$OUT" 2>"$ERR"
check "stdin renames two files" 0 $?
expect_file "$D/a.md" "a.md created"
expect_file "$D/b.md" "b.md created"
expect_nofile "$D/a.txt" "a.txt gone"

echo "== --stdin skips non-matching =="
reset
touch "$D/a.txt" "$D/b.md"
(cd "$D" && printf 'a.txt\nb.md\n' | "$BREN" --stdin .txt .md) >"$OUT" 2>"$ERR"
check "non-matching skipped" 0 $?
expect_file "$D/a.md" "a.md created"
expect_file "$D/b.md" "b.md untouched"

echo "== --stdin empty lines skipped =="
reset
touch "$D/a.txt"
(cd "$D" && printf 'a.txt\n\n\n' | "$BREN" --stdin .txt .md) >"$OUT" 2>"$ERR"
check "empty lines ignored" 0 $?
expect_file "$D/a.md" "a.md created"

echo "== --stdin missing file =="
reset
(cd "$D" && printf 'missing.txt\n' | "$BREN" --stdin .txt .md) >"$OUT" 2>"$ERR"
check "missing file exit 1" 1 $?
if [ -s "$ERR" ]; then
    PASS=$((PASS + 1)); printf 'ok   missing file writes stderr\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL missing file no stderr\n'
fi

echo "== --stdin directory rejected =="
reset
mkdir "$D/sub.txt"
(cd "$D" && printf 'sub.txt\n' | "$BREN" --stdin .txt .md) >"$OUT" 2>"$ERR"
check "directory path exit 1" 1 $?

echo "== --stdin preserves cwd-style path =="
reset
touch "$D/a.txt"
(cd "$D" && printf 'a.txt\n' | "$BREN" --stdin -n .txt .md) >"$OUT" 2>"$ERR"
if [ "$(cat "$OUT")" = "a.md" ]; then
    PASS=$((PASS + 1)); printf 'ok   stdin dry-run output is a.md (no ./)\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL stdin dry-run output: %s\n' "$(cat "$OUT")"
fi

echo "== --stdin with ./ prefix preserves style =="
reset
touch "$D/a.txt"
(cd "$D" && printf './a.txt\n' | "$BREN" --stdin -n .txt .md) >"$OUT" 2>"$ERR"
if [ "$(cat "$OUT")" = "./a.md" ]; then
    PASS=$((PASS + 1)); printf 'ok   stdin dry-run output is ./a.md\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL stdin ./ prefix output: %s\n' "$(cat "$OUT")"
fi

echo "== --null with space filename =="
reset
touch "$D/a b.txt"
(cd "$D" && printf 'a b.txt\0' | "$BREN" --null .txt .md) >"$OUT" 2>"$ERR"
check "--null space filename exit 0" 0 $?
expect_file "$D/a b.md" "a b.md created"

echo "== --null with newline in filename =="
reset
NL='
'
name="a${NL}b.txt"
touch "$D/$name"
(cd "$D" && printf 'a\nb.txt\0' | "$BREN" --null .txt .md) >"$OUT" 2>"$ERR"
check "--null newline filename exit 0" 0 $?
expect_file "$D/a${NL}b.md" "a\\nb.md created"

echo "== --null with find -print0 =="
reset
touch "$D/a.txt" "$D/b.txt"
(cd "$D" && find . -name '*.txt' -print0 | "$BREN" --null .txt .md) >"$OUT" 2>"$ERR"
check "find -print0 exit 0" 0 $?
expect_file "$D/a.md" "a.md created via find"
expect_file "$D/b.md" "b.md created via find"

echo "== --null find output preserved style =="
reset
touch "$D/a.txt"
(cd "$D" && find . -name '*.txt' -print0 | "$BREN" --null -n .txt .md) >"$OUT" 2>"$ERR"
if [ "$(cat "$OUT")" = "./a.md" ]; then
    PASS=$((PASS + 1)); printf 'ok   find -print0 dry-run is ./a.md\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL find -print0 dry-run: %s\n' "$(cat "$OUT")"
fi

echo "== --null with -0 output =="
reset
touch "$D/a.txt"
(cd "$D" && printf 'a.txt\0' | "$BREN" --null -n -0 .txt .md) >"$OUT" 2>"$ERR"
if od -An -c "$OUT" | grep -q '\\0'; then
    PASS=$((PASS + 1)); printf 'ok   --null with -0 uses NUL output\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL --null -0 no NUL\n'
fi

echo "== stdin mode skips hidden by default =="
reset
touch "$D/.hidden.txt" "$D/a.txt"
(cd "$D" && printf '.hidden.txt\na.txt\n' | "$BREN" --stdin .txt .md) >"$OUT" 2>"$ERR"
check "stdin skips hidden by default" 0 $?
expect_file "$D/.hidden.txt" "hidden untouched"
expect_file "$D/a.md" "a.md created"

echo "== stdin mode with -a processes hidden =="
reset
touch "$D/.hidden.txt"
(cd "$D" && printf '.hidden.txt\n' | "$BREN" --stdin -a .txt .md) >"$OUT" 2>"$ERR"
check "stdin -a processes hidden" 0 $?
expect_file "$D/.hidden.md" "hidden renamed with -a"

echo "== --null skips hidden by default =="
reset
touch "$D/.hidden.txt" "$D/a.txt"
(cd "$D" && printf '.hidden.txt\0a.txt\0' | "$BREN" --null .txt .md) >"$OUT" 2>"$ERR"
check "--null skips hidden by default" 0 $?
expect_file "$D/.hidden.txt" "hidden untouched"
expect_file "$D/a.md" "a.md created"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
