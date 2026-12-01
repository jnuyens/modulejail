#!/bin/sh
# Case: `-o -` keeps stdout clean when combined with the other flags that
# normally write to stdout during a generation run (gh #34).
#
# Three collisions exist, and all three must resolve the same way: the
# blacklist owns stdout, everything else goes to stderr.
#
#   1. --quiet          -> silences the summary but NOT the blacklist,
#                          because the blacklist is the requested output,
#                          not a diagnostic.
#   2. --output-format  -> the machine summary is normally on stdout and is
#                          explicitly not silenced by --quiet, so it has to
#                          move to stderr or it corrupts the stream.
#   3. --install-initramfs-hook composed with generation flags
#                       -> the hook installer's progress lines are emitted
#                          after the blacklist and would append to it.
set -eu

CASE_NAME=output-stdout-flag-interactions
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# assert_stdout_is_pure_blacklist FILE LABEL
#   The shared contract: only comments, install directives and blank lines.
assert_stdout_is_pure_blacklist() {
    _f=$1; _label=$2
    assert_grep '^# modulejail' "$_f" "$_label-has-header"
    assert_grep '^install '     "$_f" "$_label-has-install-lines"
    if grep -qvE '^(#|install |$)' "$_f"; then
        case_fail "$_label: stdout polluted: $(grep -vE '^(#|install |$)' "$_f" | head -3)"
    fi
}

# --- 1. --quiet keeps the blacklist, drops the summary ---
"$MODULEJAIL_BIN" --quiet -o - > "$CASE_TMP/q.out" 2> "$CASE_TMP/q.err" || \
    case_fail "--quiet -o - exited $? (expected 0)"
assert_stdout_is_pure_blacklist "$CASE_TMP/q.out" quiet
if [ "$(wc -c < "$CASE_TMP/q.err" | tr -d ' ')" != "0" ]; then
    case_fail "--quiet -o - should produce no stderr; got: $(cat "$CASE_TMP/q.err")"
fi

# --- 2. --output-format json puts metadata on stderr, blacklist on stdout ---
"$MODULEJAIL_BIN" --output-format json -o - > "$CASE_TMP/j.out" 2> "$CASE_TMP/j.err" || \
    case_fail "--output-format json -o - exited $? (expected 0)"
assert_stdout_is_pure_blacklist "$CASE_TMP/j.out" json
# The JSON summary must be on stderr, exactly one line, and name "-" as the
# output path so a parser can tell this was a stream render.
if [ "$(wc -l < "$CASE_TMP/j.err" | tr -d ' ')" != "1" ]; then
    case_fail "expected exactly one JSON line on stderr; got: $(cat "$CASE_TMP/j.err")"
fi
assert_grep '^\{"schema_version":1,' "$CASE_TMP/j.err" json-summary-on-stderr
assert_grep '"output_path":"-"'      "$CASE_TMP/j.err" json-output-path-is-dash
if grep -q 'schema_version' "$CASE_TMP/j.out"; then
    case_fail "machine summary leaked onto stdout alongside the blacklist"
fi

# --- 3. composed --install-initramfs-hook keeps its progress on stderr ---
MODULEJAIL_INITRAMFS_BUILDER=dracut \
    "$MODULEJAIL_BIN" -p desktop --install-initramfs-hook --dry-run -o - \
    > "$CASE_TMP/h.out" 2> "$CASE_TMP/h.err" || \
    case_fail "composed hook run exited $? (expected 0)"
assert_stdout_is_pure_blacklist "$CASE_TMP/h.out" hook
assert_grep 'would write /usr/lib/dracut/modules.d/99modulejail-strip/module-setup.sh' \
    "$CASE_TMP/h.err" hook-progress-on-stderr
if grep -q 'dracut' "$CASE_TMP/h.out"; then
    case_fail "hook installer progress leaked onto stdout"
fi

# --- 4. --dry-run -o - is redundant, not contradictory: stdout still wins ---
"$MODULEJAIL_BIN" --dry-run -o - > "$CASE_TMP/d.out" 2> "$CASE_TMP/d.err" || \
    case_fail "--dry-run -o - exited $? (expected 0)"
assert_stdout_is_pure_blacklist "$CASE_TMP/d.out" dryrun
# The blacklist must NOT be duplicated onto stderr by the dry-run branch.
if grep -q '^install ' "$CASE_TMP/d.err"; then
    case_fail "--dry-run -o - rendered the blacklist twice (stdout and stderr)"
fi

case_pass
