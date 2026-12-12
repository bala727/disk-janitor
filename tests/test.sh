#!/usr/bin/env bash
# Tests for disk-janitor. Builds throwaway folder trees with old/new files and
# checks what gets deleted. Run: tests/test.sh
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DJ="$ROOT/disk-janitor"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/xdg" XDG_RUNTIME_DIR="$WORK"

PASS=0 FAIL=0
pass() { PASS=$((PASS + 1)); printf '  \e[32m✔\e[0m %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  \e[31m✘ %s\e[0m\n' "$1"; [[ -n ${2:-} ]] && printf '%s\n' "$2" | sed 's/^/      /'; }
check() { local name=$1; shift; if "$@"; then pass "$name"; else fail "$name"; fi; }
section() { printf '\n\e[1m%s\e[0m\n' "$1"; }

# old <path> <days>: create a file (or folder, if path ends in /) last modified <days> ago
old() {
    local p=$1 days=$2
    if [[ $p == */ ]]; then mkdir -p "$p"; else mkdir -p "$(dirname "$p")"; echo data >"$p"; fi
    touch -d "$days days ago" "$p"
}

config() { cat >"$WORK/config.json"; }
dj() { "$DJ" "$@" --config "$WORK/config.json" 2>&1; }

# ---------------------------------------------------------------------------
section "files rule"
D="$WORK/logs"
old "$D/old1.log" 40; old "$D/old2.log" 35; old "$D/new.log" 5; old "$D/old.txt" 40
old "$D/sub/old3.log" 50
config <<EOF
{ "min_free_gb": 0, "rules": [ { "path": "$D", "type": "files", "pattern": "*.log", "older_than_days": 30 } ] }
EOF
out=$(dj plan)
check "plan lists old .log files" grep -q "would delete.*old1.log" <<<"$out"
check "plan deletes nothing" test -f "$D/old1.log"
check "plan total counts 3 items" grep -q "Total: 3 item" <<<"$out"
out=$(dj run)
check "run deletes old .log files" test ! -e "$D/old1.log" -a ! -e "$D/old2.log" -a ! -e "$D/sub/old3.log"
check "run keeps new files" test -f "$D/new.log"
check "run keeps files not matching pattern" test -f "$D/old.txt"
check "run writes a log file" grep -q "deleted.*old1.log" "$WORK/state/disk-janitor/disk-janitor.log"
check "oldest file is deleted first" bash -c "grep -n deleted <<<'$out' | head -1 | grep -q old3.log"

# ---------------------------------------------------------------------------
section "dirs rule with depth and keep"
D="$WORK/data/v1/images"
old "$D/line1/batchA/" 10; old "$D/line1/batchB/" 2; old "$D/filewatch/batchC/" 10; old "$D/line2/" 10
old "$WORK/data/v2/images/line1/batchD/" 10
config <<EOF
{ "min_free_gb": 0, "rules": [ { "path": "$WORK/data/v*/images", "type": "dirs", "depth": 2,
  "older_than_days": 7, "keep": ["filewatch"] } ] }
EOF
dj run >/dev/null
check "deletes old folder at depth" test ! -e "$D/line1/batchA"
check "glob in path matches every version folder" test ! -e "$WORK/data/v2/images/line1/batchD"
check "keeps recent folder" test -d "$D/line1/batchB"
check "keeps folder listed in keep" test -d "$D/filewatch/batchC"
check "does not delete shallower folders" test -d "$D/line2"

# ---------------------------------------------------------------------------
section "free-space trigger"
D="$WORK/trigger"; old "$D/a.bin" 40
config <<EOF
{ "min_free_gb": 0.000001, "rules": [ { "path": "$D", "older_than_days": 30 } ] }
EOF
out=$(dj run)
check "skips when free space is above min_free_gb" grep -q "enough free space" <<<"$out"
check "file still there" test -f "$D/a.bin"
dj run --force >/dev/null
check "--force cleans anyway" test ! -e "$D/a.bin"

# ---------------------------------------------------------------------------
section "target_free_gb stops early (oldest first)"
D="$WORK/target"
for i in 1 2 3 4 5 6; do old "$D/f$i" $((60 - i)); done   # f1 is the oldest
config <<EOF
{ "min_free_gb": 100, "target_free_gb": 3, "rules": [ { "path": "$D", "older_than_days": 30 } ] }
EOF
# Fake disk: 1 GB free per deleted file.
# shellcheck disable=SC1090,SC1091,SC2034,SC2317,SC2329  # sourcing the script to stub free_bytes
out=$(
    source "$DJ"
    free_bytes() { echo $(( (6 - $(find "$D" -type f | wc -l)) * 1073741824 )); }
    CONFIG="$WORK/config.json" MODE=run
    cmd_clean 2>&1
)
left=$(find "$D" -type f -printf '%f\n' | sort | tr '\n' ' ')
check "stops once target is reached" grep -q "target of 3 GB free reached" <<<"$out"
check "deleted exactly the 3 oldest (left: $left)" test "$left" = "f4 f5 f6 "

# ---------------------------------------------------------------------------
section "safety"
for p in / /etc /usr/lib /home "$HOME" /var; do
    config <<EOF
{ "min_free_gb": 0, "rules": [ { "path": "$p", "older_than_days": 99999 } ] }
EOF
    out=$(dj run)
    check "refuses protected path $p" grep -q "refusing to clean protected folder" <<<"$out"
done
config <<EOF
{ "min_free_gb": 0, "rules": [ { "path": "$WORK/does-not-exist", "older_than_days": 1 } ] }
EOF
check "missing path is skipped, not an error" bash -c "'$DJ' run --config '$WORK/config.json' | grep -q 'no folder matches'"

D="$WORK/symlink"; mkdir -p "$D"; old "$WORK/outside/precious" 90
ln -s "$WORK/outside" "$D/link"; touch -h -d "90 days ago" "$D/link"
config <<EOF
{ "min_free_gb": 0, "rules": [ { "path": "$D", "type": "dirs", "depth": 1, "older_than_days": 1 } ] }
EOF
dj run >/dev/null
check "does not follow symlinks out of the folder" test -f "$WORK/outside/precious"

# ---------------------------------------------------------------------------
section "config validation"
config <<<'{ "rules": [ { "type": "bogus", "older_than_days": -1, "keep": "x" } ] }'
out=$(dj validate); rc=$?
check "invalid config exits non-zero" test "$rc" -ne 0
check "reports missing path" grep -q '"path" is required' <<<"$out"
check "reports bad type" grep -q '"type" must be' <<<"$out"
check "reports negative age" grep -q '"older_than_days" must be' <<<"$out"
check "reports keep not a list" grep -q '"keep" must be a list' <<<"$out"
config <<<'{ not json'
check "broken JSON is reported" bash -c "'$DJ' validate --config '$WORK/config.json' 2>&1 | grep -q 'not valid JSON'"
config <<<'{ "rules": [] }'
check "empty rules rejected" bash -c "'$DJ' validate --config '$WORK/config.json' 2>&1 | grep -q 'non-empty list'"

# ---------------------------------------------------------------------------
section "init, check, cli"
"$DJ" init >/dev/null 2>&1
check "init writes example config" test -f "$WORK/xdg/disk-janitor/config.json"
check "example config is valid" "$DJ" validate --config "$WORK/xdg/disk-janitor/config.json"
check "init refuses to overwrite" bash -c "! '$DJ' init >/dev/null 2>&1"
out=$("$DJ" check 2>&1); rc=$?
check "check prints a table (exit $rc)" bash -c "grep -q MOUNT <<<'$out' && [[ $rc == 0 || $rc == 2 ]]"
check "unknown command fails" bash -c "! '$DJ' frobnicate >/dev/null 2>&1"
check "bad schedule time rejected" bash -c "! '$DJ' schedule 25:00 >/dev/null 2>&1"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
