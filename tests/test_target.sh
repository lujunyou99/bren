#!/bin/sh
# test_target.sh - tests for bren module 3
# Usage: sh test_target.sh [path-to-bren]

set -u
BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_target: cannot execute '$BREN'" >&2
    exit 2
fi

# 规范成绝对路径，避免 run_in 里 cd 之后找不到 ./bren
case "$BREN" in
    /*) ;;
    *)
        BREN="$(cd "$(dirname "$BREN")" && pwd)/$(basename "$BREN")"
        ;;
esac

PASS=0
FAIL=0
TMPDIR_T="$(mktemp -d)" || exit 2
trap 'rm -rf "$TMPDIR_T"' EXIT

D="$TMPDIR_T/d"
OUT="$TMPDIR_T/out"
ERR="$TMPDIR_T/err"

reset() {
    rm -rf "$D"
    mkdir -p "$D"
}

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
    PASS=$((PASS + 1))
    printf 'ok   %s\n' "$desc"
}

out_has() {
    if grep -qF -- "$2" "$OUT"; then
        PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else
        FAIL=$((FAIL + 1)); printf 'FAIL %s (missing: %s)\n' "$1" "$2"
        printf '  out: %s\n' "$(cat "$OUT")"
    fi
}

out_lacks() {
    if ! grep -qF -- "$2" "$OUT"; then
        PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else
        FAIL=$((FAIL + 1)); printf 'FAIL %s (should not contain: %s)\n' "$1" "$2"
        printf '  out: %s\n' "$(cat "$OUT")"
    fi
}

out_empty() {
    if [ ! -s "$OUT" ]; then
        PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else
        FAIL=$((FAIL + 1)); printf 'FAIL %s (out not empty: %s)\n' "$1" "$(cat "$OUT")"
    fi
}

echo "== basic target name =="
reset
touch "$D/a.txt" "$D/b.txt"
run_in "$D" 0 "two files, no conflict" -- -n .txt .md .
out_has "a.txt planned to a.md" "a.md"
out_has "b.txt planned to b.md" "b.md"

echo "== conflict numbering =="
reset
touch "$D/a.txt" "$D/a.md"
run_in "$D" 0 "a.md exists, expect a-1.md" -- -n .txt .md .
out_has "numbered target a-1.md" "a-1.md"
out_lacks "no unnumbered a.md" "a.md"

reset
touch "$D/a.txt" "$D/a.md" "$D/a-1.md"
run_in "$D" 0 "a.md and a-1.md exist, expect a-2.md" -- -n .txt .md .
out_has "numbered target a-2.md" "a-2.md"
out_lacks "no a-1.md" "a-1.md"
out_lacks "no a.md" "a.md"

echo "== stem empty skip =="
reset
touch "$D/.txt"
run_in "$D" 0 ".txt only: no output" -- -n .txt .md .
out_empty ".txt skipped (empty stem)"

echo "== case sensitivity =="
reset
touch "$D/a.TXT"
run_in "$D" 0 "default: .TXT not matched" -- -n .txt .md .
out_empty "case-sensitive default: no match"

reset
touch "$D/a.TXT"
run_in "$D" 0 "-i: .TXT matched" -- -i -n .txt .md .
out_has "-i matched a.md" "a.md"

echo "== non-regular files skipped =="
reset
mkdir "$D/a.txt"
run_in "$D" 0 "directory a.txt skipped" -- -n .txt .md .
out_empty "directory skipped"

echo "== force =="
reset
touch "$D/a.txt" "$D/a.md"
run_in "$D" 0 "-f: use unnumbered target" -- -f -n .txt .md .
out_has "forced target is a.md" "a.md"
out_lacks "no numbering" "a-1.md"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
