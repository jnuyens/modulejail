#!/bin/sh
# Case: the "a newer release is available" notices go to stderr, and they do
# not corrupt a `-o -` stream (gh #34).
#
# These three lines were on stdout up to 1.6.3, while the sibling
# "no curl/wget in PATH" notice in the same function was already on stderr
# and the function's own contract comment claimed stderr. That split made
# modulejail's stdout unusable in a pipeline.
#
# The second half is the combination that actually matters for the reporter's
# use case: a configuration management system pipes `-o -` while the update
# check is live. If the notice lands on stdout it is appended to the
# blacklist and modprobe later chokes on it.
#
# Drives the real code path with a file:// tags endpoint, the same technique
# tests/cases/update-check-build-switch.sh uses. That needs curl (wget has no
# file:// support); without it the behavioural half is skipped and the static
# guard still runs.
set -eu

CASE_NAME=update-notice-on-stderr
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# --- Static guard: no "notice:" printf may skip >&2 ---
# Continuation lines (printf '...' \ <newline> args >&2) are joined first so
# the redirection is seen on the logical line.
awk '
    { line = line $0
      if (sub(/\\$/, "", line)) { next }
      logical = line; line = ""; lineno = NR }
    logical ~ /printf/ && logical ~ /modulejail: notice:/ {
        if (logical !~ />&2/) {
            printf "line %d: notice printf without >&2\n", lineno
            bad = 1
        }
    }
    END { exit bad ? 1 : 0 }
' "$MODULEJAIL_BIN" > "$CASE_TMP/offenders" || \
    case_fail "notice printf without stderr redirection:
$(cat "$CASE_TMP/offenders")"

# The guard must be looking at something; a rename would make it vacuous.
grep -q 'modulejail: notice: a newer release is available' "$MODULEJAIL_BIN" || \
    case_fail "guard found no update-notice strings; the check has gone stale"

if ! command -v curl >/dev/null 2>&1; then
    printf '[%s] note: curl not found, skipping the behavioural half\n' "$CASE_NAME"
    case_pass
fi

printf '[\n  {\n    "name": "v99.0.0",\n    "zipball_url": "x"\n  }\n]\n' > "$CASE_TMP/tags.json"
URL="file://$CASE_TMP/tags.json"

# --- 1. Normal file run: notice on stderr, nothing on stdout but the summary ---
set +e
env -u MODULEJAIL_NO_UPDATE_CHECK MODULEJAIL_UPDATE_URL="$URL" \
    "$MODULEJAIL_BIN" -o "$CASE_TMP/out.conf" \
    > "$CASE_TMP/f.out" 2> "$CASE_TMP/f.err"
rc=$?
set -e
assert_eq 0 "$rc" file-mode-exit-code

assert_grep 'newer release is available: v99\.0\.0' "$CASE_TMP/f.err" notice-on-stderr
assert_grep 'releases/latest'                       "$CASE_TMP/f.err" notice-url-on-stderr
assert_grep 'MODULEJAIL_NO_UPDATE_CHECK=1'          "$CASE_TMP/f.err" notice-optout-on-stderr
if grep -q 'notice:' "$CASE_TMP/f.out"; then
    case_fail "update notice on stdout: $(grep 'notice:' "$CASE_TMP/f.out")"
fi

# --- 2. -o - with the update check live: stdout stays a pure blacklist ---
set +e
env -u MODULEJAIL_NO_UPDATE_CHECK MODULEJAIL_UPDATE_URL="$URL" \
    "$MODULEJAIL_BIN" -o - \
    > "$CASE_TMP/s.out" 2> "$CASE_TMP/s.err"
rc=$?
set -e
assert_eq 0 "$rc" stdout-mode-exit-code

# The notice fired (proving the check ran) but only on stderr.
assert_grep 'newer release is available: v99\.0\.0' "$CASE_TMP/s.err" stream-notice-on-stderr
assert_grep '^# modulejail' "$CASE_TMP/s.out" stream-has-header
assert_grep '^install '     "$CASE_TMP/s.out" stream-has-install-lines
if grep -qvE '^(#|install |$)' "$CASE_TMP/s.out"; then
    case_fail "update check polluted the -o - stream: $(grep -vE '^(#|install |$)' "$CASE_TMP/s.out" | head -3)"
fi

case_pass
