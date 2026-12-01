#!/bin/sh
# Case: `-o -` refuses to be redirected into a modprobe.d file, and refuses
# nothing else (gh #34).
#
# `modulejail -o - > /etc/modprobe.d/modulejail-blacklist.conf` looks
# equivalent to `-o /etc/modprobe.d/modulejail-blacklist.conf` and is not.
# The shell opens the target with O_TRUNC before modulejail starts, so for
# the whole run modprobe reads an empty policy, a failed run leaves it
# truncated, and the mode comes from the umask rather than the enforced 0644.
# The guard cannot un-truncate the file; it converts a silent recurring race
# into an immediate error that names the flag to use instead.
#
# The negative half matters as much as the positive one. Piping into a
# configuration management system is the entire point of `-o -`, so a guard
# that fires on a pipe, a terminal, /dev/null or a staging file elsewhere
# would break the feature it is protecting.
set -eu

CASE_NAME=output-stdout-refuses-modprobe-d
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# The guard reads the real target behind fd 1, which needs /proc and
# readlink. It fails open without them, so the behavioural assertions below
# cannot run on a host that lacks either.
if [ ! -e /proc/self/fd/1 ] || ! command -v readlink >/dev/null 2>&1; then
    printf '[%s] note: no /proc or no readlink, skipping\n' "$CASE_NAME"
    case_pass
fi

EX_CANTCREAT=73

# --- 1. Refused: a modprobe.d path, with the pre-existing content gone ---
# Any directory with a modprobe.d component reproduces it; the case must not
# write into the host's real /etc/modprobe.d.
mkdir -p "$CASE_TMP/etc/modprobe.d"
TARGET=$CASE_TMP/etc/modprobe.d/modulejail-blacklist.conf
printf 'install pre_existing /bin/true\n' > "$TARGET"

set +e
"$MODULEJAIL_BIN" -o - > "$TARGET" 2> "$CASE_TMP/err"
rc=$?
set -e
assert_eq "$EX_CANTCREAT" "$rc" refusal-exit-code

assert_grep 'error: -o - is redirected into .*/modprobe\.d/modulejail-blacklist\.conf' \
    "$CASE_TMP/err" refusal-names-the-target
assert_grep 'error: .*truncated that file before modulejail started' \
    "$CASE_TMP/err" refusal-explains-the-truncation
assert_grep "error: use -o $TARGET instead" \
    "$CASE_TMP/err" refusal-names-the-right-flag

# The file is empty because the shell truncated it, not because modulejail
# wrote to it. Asserting this keeps the man page's claim honest: the guard
# reports the damage, it does not prevent it.
assert_eq 0 "$(wc -c < "$TARGET" | tr -d ' ')" target-was-already-truncated

# --- 2. Refused: append redirection into the same file ---
set +e
"$MODULEJAIL_BIN" -o - >> "$TARGET" 2> "$CASE_TMP/err-append"
rc=$?
set -e
assert_eq "$EX_CANTCREAT" "$rc" append-also-refused

# --- 3. Allowed: a pipe, which is the supported use ---
set +e
"$MODULEJAIL_BIN" -o - 2> "$CASE_TMP/err-pipe" | cat > "$CASE_TMP/piped"
rc=$?
set -e
assert_eq 0 "$rc" pipe-exit-code
assert_grep '^install ' "$CASE_TMP/piped" pipe-carries-blacklist
if grep -q 'is redirected into' "$CASE_TMP/err-pipe"; then
    case_fail "guard false-fired on a pipe"
fi

# --- 4. Allowed: /dev/null ---
set +e
"$MODULEJAIL_BIN" -o - > /dev/null 2> "$CASE_TMP/err-devnull"
rc=$?
set -e
assert_eq 0 "$rc" devnull-exit-code
if grep -q 'is redirected into' "$CASE_TMP/err-devnull"; then
    case_fail "guard false-fired on /dev/null"
fi

# --- 5. Allowed: a staging file outside modprobe.d ---
# A configuration management system that renders to a scratch path first is
# doing the right thing and must not be stopped.
mkdir -p "$CASE_TMP/staging"
set +e
"$MODULEJAIL_BIN" -o - > "$CASE_TMP/staging/blacklist.conf" 2> "$CASE_TMP/err-staging"
rc=$?
set -e
assert_eq 0 "$rc" staging-exit-code
assert_grep '^install ' "$CASE_TMP/staging/blacklist.conf" staging-carries-blacklist
if grep -q 'is redirected into' "$CASE_TMP/err-staging"; then
    case_fail "guard false-fired on a staging path outside modprobe.d"
fi

# --- 6. Allowed: a file merely named modprobe.d ---
# The guard matches a path *component*, so this is not a modprobe.d drop-in
# and refusing it would be overreach.
set +e
"$MODULEJAIL_BIN" -o - > "$CASE_TMP/staging/modprobe.d" 2> "$CASE_TMP/err-named"
rc=$?
set -e
assert_eq 0 "$rc" file-named-modprobe-d-allowed

# --- 7. Unaffected: -o PATH into modprobe.d still works and is still 0644 ---
# The guard must not have leaked into the real write path, which is the safe
# way to do exactly what case 1 refuses.
"$MODULEJAIL_BIN" -o "$CASE_TMP/etc/modprobe.d/written.conf" \
    > "$CASE_TMP/out-file" 2> "$CASE_TMP/err-file" || \
    case_fail "-o PATH into modprobe.d exited $?; stderr=$(cat "$CASE_TMP/err-file")"
assert_grep '^install ' "$CASE_TMP/etc/modprobe.d/written.conf" file-mode-still-writes

# Portable octal mode (GNU stat on Linux, BSD stat on macOS).
file_mode() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }
assert_eq 644 "$(file_mode "$CASE_TMP/etc/modprobe.d/written.conf")" file-mode-still-0644

case_pass
