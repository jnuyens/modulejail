#!/bin/sh
# Case: --install-initramfs-hook --dry-run on a dracut-simulated host
# prints the dracut target paths and the recommended regen command, and
# does NOT write any file.
#
# Uses MODULEJAIL_INITRAMFS_BUILDER=dracut to force detection without
# requiring dracut to be installed on the dev host.
set -eu

CASE_NAME=install-initramfs-hook-dracut-dry-run
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# Sentinel: no real write happened.
#
# The sentinel path can exist before this run: a packaged modulejail install
# owns it (the .rpm ships the dracut module, the .deb postinst creates the
# initramfs-tools hook), so mere presence proves nothing and asserting
# absence makes the case fail on any host with modulejail installed. Compare
# the state before and after instead, so the case tests what --dry-run did
# rather than what the host happens to have lying around.
SENTINEL=/usr/lib/dracut/modules.d/99modulejail-strip/module-setup.sh
sentinel_state() {
    if [ -e "$SENTINEL" ]; then sha256sum < "$SENTINEL"; else echo absent; fi
}
sentinel_before=$(sentinel_state)

set +e
MODULEJAIL_INITRAMFS_BUILDER=dracut \
    "$MODULEJAIL_BIN" --install-initramfs-hook --dry-run \
    > "$CASE_TMP/stdout" 2> "$CASE_TMP/stderr"
rc=$?
set -e

assert_eq 0 "$rc" "dracut-dry-run-exit-code"

assert_grep '^modulejail: dry-run: would write /usr/lib/dracut/modules.d/99modulejail-strip/module-setup.sh \(0755\)$' \
    "$CASE_TMP/stdout" dracut-dry-run-target-path
assert_grep 'dracut --force --regenerate-all' \
    "$CASE_TMP/stdout" dracut-dry-run-regen-command

sentinel_after=$(sentinel_state)
if [ "$sentinel_before" != "$sentinel_after" ]; then
    case_fail "--dry-run created or modified $SENTINEL (should be no-op)"
fi

case_pass
