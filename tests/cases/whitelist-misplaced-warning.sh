#!/bin/sh
# Case: a whitelist-shaped file left in modprobe.d is reported, not ignored.
#
# Issue #35: an operator put their whitelist at
# /etc/modprobe.d/modulejail-whitelist.conf instead of
# /etc/modulejail/whitelist.conf. modulejail never reads modprobe.d for
# whitelists, so the run looked normal while blacklisting every name on
# the list. Nothing on stderr said so.
#
# Four assertions, three of them about NOT warning, because a warning
# that cries wolf on a legitimate modprobe.d file is worse than silence:
#   1. fires   - bare module names in a *whitelist*.conf, no whitelist in effect
#   2. silent  - --no-whitelist-file passed (the omission is deliberate)
#   3. silent  - the file holds only real modprobe directives
#   4. silent  - a whitelist IS in effect at the default path
set -eu

CASE_NAME=whitelist-misplaced-warning
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# Synthetic modprobe.d, so the case never reads the host's real one.
FAKE_MODPROBE_D=$CASE_TMP/modprobe.d
mkdir -p "$FAKE_MODPROBE_D"
MODULEJAIL_MODPROBE_D=$FAKE_MODPROBE_D
export MODULEJAIL_MODPROBE_D

MISPLACED=$FAKE_MODPROBE_D/modulejail-whitelist.conf
printf '%s\n' \
    '# /etc/modulejail/whitelist.conf' \
    '# One module per line.' \
    '' \
    '#nft_compat' \
    'vfio_pci' \
    'sctp' > "$MISPLACED"
chmod 0644 "$MISPLACED"

run_mj() {
    # $1 = stderr capture path; remaining args passed through.
    _err=$1
    shift
    set +e
    "$MODULEJAIL_BIN" "$@" -o "$CASE_TMP/out.conf" \
        > "$CASE_TMP/stdout" 2> "$_err"
    _rc=$?
    set -e
    [ "$_rc" -eq 0 ] || case_fail "modulejail exited $_rc (expected 0); stderr: $(cat "$_err")"
}

# --- 1. The warning fires, and the run still succeeds ---------------------
run_mj "$CASE_TMP/err1"
assert_grep 'warning: .*modulejail-whitelist.conf holds bare module names' \
    "$CASE_TMP/err1" misplaced-warning-named-the-file
assert_grep 'sudo mv ' "$CASE_TMP/err1" misplaced-warning-gives-the-move
assert_grep 'no-whitelist-file if that file is not' \
    "$CASE_TMP/err1" misplaced-warning-gives-the-opt-out

# The warning must not change what gets written: the names in the
# misplaced file are still blacklisted, because it is still not read.
assert_grep '^install vfio_pci ' "$CASE_TMP/out.conf" misplaced-file-still-not-applied

# --- 2. Silent when the operator opted out --------------------------------
run_mj "$CASE_TMP/err2" --no-whitelist-file
if grep -q 'bare module names' "$CASE_TMP/err2"; then
    case_fail "warned despite --no-whitelist-file"
fi

# --- 3. Silent on a file that is actually modprobe directives -------------
rm -f "$MISPLACED"
DIRECTIVES=$FAKE_MODPROBE_D/site-whitelist.conf
printf '%s\n' \
    '# site policy' \
    'blacklist pcspkr' \
    'options e1000e InterruptThrottleRate=1' \
    'install usb_storage /bin/false' > "$DIRECTIVES"
chmod 0644 "$DIRECTIVES"
run_mj "$CASE_TMP/err3"
if grep -q 'bare module names' "$CASE_TMP/err3"; then
    case_fail "warned about $DIRECTIVES, which holds only modprobe directives"
fi
rm -f "$DIRECTIVES"

# --- 4. Silent when a real whitelist IS in effect -------------------------
# Assign and export separately rather than as a `VAR=x func` prefix: whether
# that prefix survives a function call is unspecified in POSIX, and this
# suite also runs under dash and busybox ash.
printf 'vfio_pci\n' > "$CASE_TMP/real-whitelist.conf"
chmod 0644 "$CASE_TMP/real-whitelist.conf"
printf '%s\n' 'vfio_pci' 'sctp' > "$MISPLACED"
chmod 0644 "$MISPLACED"
MODULEJAIL_DEFAULT_WHITELIST_FILE=$CASE_TMP/real-whitelist.conf
export MODULEJAIL_DEFAULT_WHITELIST_FILE
run_mj "$CASE_TMP/err4"
if grep -q 'bare module names' "$CASE_TMP/err4"; then
    case_fail "warned while a whitelist at the default path was in effect"
fi
assert_grep 'using default whitelist file' "$CASE_TMP/err4" default-whitelist-still-detected

case_pass
