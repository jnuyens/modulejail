#!/bin/sh
# Case: `-o -` writes the blacklist to stdout, creates no file, and keeps
# stdout free of every diagnostic (gh #34).
#
# The contract this locks: `modulejail -o - 2>/dev/null` yields exactly the
# bytes a modprobe.d file would contain. A configuration management system
# can pipe that straight into its own atomic writer. If any summary, notice
# or progress line leaks back onto stdout the stream stops being usable, so
# this case fails on the first "modulejail: " line it finds there.
set -eu

CASE_NAME=output-stdout-clean-stream
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# Stage a default whitelist file so the "info:" diagnostic fires during this
# run. It belongs on stderr; stdout must stay clean regardless.
DWL=$CASE_TMP/etc-default-whitelist.conf
printf '# default whitelist for stdout test\next4\n' > "$DWL"
chmod 0644 "$DWL"
MODULEJAIL_DEFAULT_WHITELIST_FILE=$DWL
export MODULEJAIL_DEFAULT_WHITELIST_FILE

# Run from a scratch directory so a stray relative write is visible.
WORK=$CASE_TMP/cwd
mkdir -p "$WORK"
cd "$WORK"

"$MODULEJAIL_BIN" -o - > "$CASE_TMP/stdout" 2> "$CASE_TMP/stderr" || \
    case_fail "modulejail -o - exited $? (expected 0); stderr=$(cat "$CASE_TMP/stderr")"

# --- stdout carries a complete, well-formed blacklist ---
assert_grep '^# modulejail' "$CASE_TMP/stdout" stdout-header-line-1
assert_grep '^# https://modulejail.com$' "$CASE_TMP/stdout" stdout-header-line-2
assert_grep '^# profile:' "$CASE_TMP/stdout" stdout-header-line-3
assert_grep '^# kernel:' "$CASE_TMP/stdout" stdout-header-line-4
assert_grep '^# fingerprint: sha256:[0-9a-f]{64}$' "$CASE_TMP/stdout" stdout-header-line-5
assert_grep '^# install-line:' "$CASE_TMP/stdout" stdout-header-line-6
assert_grep '^# invocation:' "$CASE_TMP/stdout" stdout-header-line-7
assert_grep '^# Do not edit by hand' "$CASE_TMP/stdout" stdout-header-line-8
assert_grep '^install ' "$CASE_TMP/stdout" stdout-has-install-lines

# --- stdout carries nothing else ---
if grep -qE '^modulejail: ' "$CASE_TMP/stdout"; then
    case_fail "diagnostic leaked onto stdout: $(grep -E '^modulejail: ' "$CASE_TMP/stdout" | head -3)"
fi
if grep -qvE '^(#|install |$)' "$CASE_TMP/stdout"; then
    case_fail "unexpected line on stdout: $(grep -vE '^(#|install |$)' "$CASE_TMP/stdout" | head -3)"
fi

# --- the summary moved to stderr and names the stream, not a path ---
assert_grep '^modulejail: blacklisted [0-9]+ of [0-9]+ modules \(profile=[a-z]+\) -> stdout$' \
    "$CASE_TMP/stderr" summary-on-stderr
if grep -qE -- '-> -$' "$CASE_TMP/stderr"; then
    case_fail "summary printed the raw '-' sentinel instead of naming stdout"
fi
assert_grep '^modulejail: info: using default whitelist file' "$CASE_TMP/stderr" info-on-stderr

# --- nothing was written to disk ---
# A literal file named "-" is what a naive implementation would create by
# treating the sentinel as a path. The dotfile glob catches a leaked
# mktemp staging file from the atomic write path.
if [ -e "$WORK/-" ]; then
    case_fail "-o - created a literal file named '-' in the working directory"
fi
for orphan in "$WORK"/.modulejail-blacklist.conf.* "$WORK"/*; do
    if [ -e "$orphan" ]; then
        case_fail "-o - left a file behind: $orphan"
    fi
done

case_pass
