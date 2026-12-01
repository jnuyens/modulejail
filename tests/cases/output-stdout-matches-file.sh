#!/bin/sh
# Case: `-o -` renders the same blacklist as `-o PATH`, modulo the one line
# that legitimately differs (gh #34).
#
# A configuration management system diffs the rendered content against what
# is live on the host to decide whether to rewrite. That only works if the
# two rendering paths agree. They agree on everything except `# invocation:`,
# which records the actual argv and therefore differs by construction. This
# case pins both halves of that statement: equality everywhere else, and a
# difference confined to exactly that one line.
set -eu

CASE_NAME=output-stdout-matches-file
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

FILE=$CASE_TMP/from-file.conf
STREAM=$CASE_TMP/from-stdout.conf

"$MODULEJAIL_BIN" -p desktop -o "$FILE" >/dev/null 2>&1 || \
    case_fail "modulejail -o PATH exited $? (expected 0)"
"$MODULEJAIL_BIN" -p desktop -o - > "$STREAM" 2>/dev/null || \
    case_fail "modulejail -o - exited $? (expected 0)"

# Both must be non-empty.
[ -s "$FILE" ]   || case_fail "file-mode output is empty"
[ -s "$STREAM" ] || case_fail "stdout-mode output is empty"

# The fingerprint is a function of the inputs, not of the output path, so it
# MUST match across the two modes. If it ever diverges, a CM system would
# rewrite the file on every run.
fp_file=$(grep '^# fingerprint: ' "$FILE")
fp_stream=$(grep '^# fingerprint: ' "$STREAM")
assert_eq "$fp_file" "$fp_stream" fingerprint-identical

# Every line except the invocation must be byte-identical.
grep -v '^# invocation: ' "$FILE"   > "$CASE_TMP/file-body"
grep -v '^# invocation: ' "$STREAM" > "$CASE_TMP/stream-body"
if ! cmp -s "$CASE_TMP/file-body" "$CASE_TMP/stream-body"; then
    case_fail "stdout and file renderings differ beyond the invocation line:
$(diff -u "$CASE_TMP/file-body" "$CASE_TMP/stream-body" | head -20)"
fi

# And the invocation line must be present in both, recording each argv.
assert_grep '^# invocation: .* -o -$'   "$STREAM" stream-invocation-records-dash
assert_grep '^# invocation: .*from-file\.conf$' "$FILE" file-invocation-records-path

case_pass
