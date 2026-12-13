#!/bin/sh
# Case: the generated file records which external whitelist shaped it.
#
# Issue #35: the reporter's whitelist sat at a path modulejail does not
# read, so it was never applied and every name on it was blacklisted.
# Nothing in the output said so, because the "using default whitelist
# file" info line only appears when the file IS found: a missing
# whitelist and a misplaced one produced identical output.
#
# The header now carries "# whitelist: none" or the path and the number
# of names read, so the question "did my whitelist apply?" is answered
# by the file itself.
set -eu

CASE_NAME=whitelist-recorded-in-header
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

run_mj() {
    _out=$1
    shift
    set +e
    "$MODULEJAIL_BIN" "$@" -o "$_out" > "$CASE_TMP/stdout" 2> "$CASE_TMP/stderr"
    _rc=$?
    set -e
    [ "$_rc" -eq 0 ] || case_fail "modulejail exited $_rc; stderr: $(cat "$CASE_TMP/stderr")"
}

# --- 1. No whitelist in effect: say so, do not stay silent ----------------
# case-env.sh points the default whitelist path at a file that does not
# exist, which is the state under test.
run_mj "$CASE_TMP/out1.conf"
assert_grep '^# whitelist: none$' "$CASE_TMP/out1.conf" absent-recorded-as-none

# --- 2. Default path present: the path and the count ----------------------
printf '%s\n' 'vfio_pci' 'sctp' > "$CASE_TMP/whitelist.conf"
chmod 0644 "$CASE_TMP/whitelist.conf"
MODULEJAIL_DEFAULT_WHITELIST_FILE=$CASE_TMP/whitelist.conf
export MODULEJAIL_DEFAULT_WHITELIST_FILE
run_mj "$CASE_TMP/out2.conf"
assert_grep '^# whitelist: .*/whitelist\.conf \(2 names\)$' \
    "$CASE_TMP/out2.conf" present-records-path-and-count

# The count must be the names actually read, not the file's line count:
# comments and blank lines do not count.
printf '%s\n' '# a comment' '' 'vfio_pci' '#sctp' > "$CASE_TMP/whitelist.conf"
run_mj "$CASE_TMP/out3.conf"
assert_grep '^# whitelist: .*/whitelist\.conf \(1 names\)$' \
    "$CASE_TMP/out3.conf" count-excludes-comments-and-blanks

# And the kept module really is kept, so the header is not just decoration.
if grep -q '^install vfio_pci ' "$CASE_TMP/out3.conf"; then
    case_fail "header claimed a whitelist was read but vfio_pci was blacklisted anyway"
fi

# --- 3. Opted out: none, even if a default file exists --------------------
run_mj "$CASE_TMP/out4.conf" --no-whitelist-file
assert_grep '^# whitelist: none$' "$CASE_TMP/out4.conf" opt-out-recorded-as-none

# --- 4. The header stays one line and keeps its place ---------------------
_n=$(grep -c '^# whitelist:' "$CASE_TMP/out2.conf")
[ "$_n" -eq 1 ] || case_fail "expected exactly one '# whitelist:' header line, got $_n"
# The field must stay BELOW line 5. tests/lib/run-in-fixture.sh and
# tests/run-ssh-hosts.sh pin "# modulejail VERSION" at line 1 and
# "# fingerprint:" at line 5 across every distro, so a header field
# inserted above the fingerprint breaks the container matrix. Guard that
# here too, where it fails in one second instead of in CI.
_line=$(grep -n '^# whitelist:' "$CASE_TMP/out2.conf" | cut -d: -f1)
[ "$_line" -gt 5 ] || case_fail "whitelist header at line $_line pushes the fingerprint off line 5"
assert_grep '^# fingerprint: sha256:[0-9a-f]{64}$' "$CASE_TMP/out2.conf" fingerprint-still-present
_fp_line=$(grep -n '^# fingerprint:' "$CASE_TMP/out2.conf" | cut -d: -f1)
[ "$_fp_line" -eq 5 ] || case_fail "fingerprint moved to line $_fp_line (the fixture matrix pins line 5)"

case_pass
