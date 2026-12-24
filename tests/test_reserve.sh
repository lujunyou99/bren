#!/bin/sh
# test_reserve.sh - tests for bren module 6: reserved target names
# Usage: sh test_reserve.sh [path-to-bren]

set -u
BREN="${1:-./bren}"
if [ ! -x "$BREN" ]; then
    echo "test_reserve: cannot execute '$BREN'" >&2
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

out_has() {
    if grep -qF -- "$2" "$OUT"; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (missing %s)\n' "$1" "$2"
         printf '  out: %s\n' "$(cat "$OUT")"; fi
}

out_count() {
    n="$(grep -cF -- "$2" "$OUT")"
    if [ "$n" -eq "$3" ]; then PASS=$((PASS + 1)); printf 'ok   %s (x%s)\n' "$1" "$3"
    else FAIL=$((FAIL + 1)); printf 'FAIL %s (want x%s got x%s)\n' "$1" "$3" "$n"
         printf '  out: %s\n' "$(cat "$OUT")"; fi
}

echo "== same-batch collision with -i =="
reset
touch "$D/a.TXT" "$D/a.txt"
run_in "$D" 0 "-n -i: both plan a.md or a-1.md" -- -i -n .txt .md .
out_count "a.md appears once" "a.md" 1
out_has "a-1.md appears" "a-1.md"

echo "== dry-run matches actual execution =="
reset
touch "$D/a.TXT" "$D/a.txt"
(cd "$D" && "$BREN" -i -n .txt .md .) >"$OUT.dry" 2>/dev/null
(cd "$D" && "$BREN" -i -v .txt .md .) >"$OUT.real" 2>/dev/null
if cmp -s "$OUT.dry" "$OUT.real"; then
    PASS=$((PASS + 1)); printf 'ok   dry-run output equals actual output\n'
else
    FAIL=$((FAIL + 1))
    printf 'FAIL dry-run != actual\n  dry: %s\n  real: %s\n' \
        "$(cat "$OUT.dry")" "$(cat "$OUT.real")"
fi

echo "== existing target + batch conflict =="
reset
touch "$D/a.txt" "$D/a.TXT" "$D/a.md"
run_in "$D" 0 "-i -n: a.md exists, expect a-1/a-2" -- -i -n .txt .md .
out_count "a-1.md appears once" "a-1.md" 1
out_count "a-2.md appears once" "a-2.md" 1

echo "== force still respects batch reservation =="
reset
touch "$D/a.TXT" "$D/a.txt"
run_in "$D" 0 "-f -i -n: no double a.md" -- -f -i -n .txt .md .
out_count "a.md appears once" "a.md" 1
out_has "a-1.md appears" "a-1.md"

echo "== different directories do not collide =="
reset
mkdir -p "$D/x" "$D/y"
touch "$D/x/a.txt" "$D/y/a.txt"
run_in "$D" 0 "two dirs, both a.md" -- -n .txt .md x y
out_count "a.md planned once per dir" "a.md" 2
if grep -qF 'x/a.md' "$OUT" && grep -qF 'y/a.md' "$OUT"; then
    PASS=$((PASS + 1)); printf 'ok   both x/a.md and y/a.md planned\n'
else
    FAIL=$((FAIL + 1)); printf 'FAIL cross-dir reservation wrong\n'
fi

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
