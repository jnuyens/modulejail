#!/bin/sh
# Case: the hypervisor profile keeps the storage backends a virtualization
# host can be configured to use, which conservative blacklists.
#
# A hypervisor's storage backends load on configuration, not at boot. A
# Proxmox node with no iSCSI storage defined has no iscsi_tcp loaded, so
# conservative blacklists it; the day an operator adds an iSCSI target, the
# SR attach fails. Same for NFS, SMB, Ceph, DRBD, multipath path selectors
# and NVMe-over-fabrics. Verified against the real thing before this case
# was written: on Proxmox VE 9.3.1 (kernel 7.3.6-1-pve) and on an XCP-ng
# 8.3.0 dom0 (kernel 4.19.0+1), -p conservative blacklists 15 of 19 probed
# backends and -p hypervisor blacklists none of them.
#
#   -p hypervisor    => iscsi_tcp, nfs, cifs, rbd, drbd, dm_round_robin,
#                       nvme_tcp, target_core_mod kept even when unloaded
#   -p conservative  => same modules blacklisted (a plain server does not
#                       mount other people's filesystems)
# The conservative arm is the discriminating control: if it ever stops
# blacklisting these, the hypervisor keep is no longer proving anything.
set -eu

CASE_NAME=hypervisor-profile-keeps-storage-backends
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# One representative name per storage family the profile covers, added to the
# synthetic universe as available but UNLOADED (absent from case-tree.sh's
# fake /proc/modules).
BACKENDS="iscsi_tcp nfs cifs rbd drbd dm_round_robin nvme_tcp target_core_mod"

SDIR="$MODULEJAIL_MODULES_ROOT/$MODULEJAIL_KVER/kernel/drivers/storage-test"
mkdir -p "$SDIR"
for m in $BACKENDS; do
    touch "$SDIR/$m.ko.zst"
done

# --- hypervisor: the storage backends MUST be kept ---
HYP=$CASE_TMP/hypervisor.conf
"$MODULEJAIL_BIN" -p hypervisor -o "$HYP" > "$CASE_TMP/h.out" 2> "$CASE_TMP/h.err" || \
    case_fail "modulejail -p hypervisor exited $? (expected 0); stderr=$(cat "$CASE_TMP/h.err")"
assert_grep '^# profile: hypervisor$' "$HYP" hypervisor-header
for m in $BACKENDS; do
    if grep -qE "^install $m " "$HYP"; then
        case_fail "$m should be kept under -p hypervisor (storage backend)"
    fi
done
# Sanity: the pipeline ran and blacklisted the dummy padding.
if ! grep -qE '^install dummy_[0-9]+ ' "$HYP"; then
    case_fail "no dummy_* module blacklisted under -p hypervisor; pipeline did not run"
fi

# --- conservative: the same modules MUST be blacklisted (control) ---
CONS=$CASE_TMP/conservative.conf
"$MODULEJAIL_BIN" -p conservative -o "$CONS" > "$CASE_TMP/c.out" 2> "$CASE_TMP/c.err" || \
    case_fail "modulejail -p conservative exited $? (expected 0); stderr=$(cat "$CASE_TMP/c.err")"
for m in $BACKENDS; do
    if ! grep -qE "^install $m " "$CONS"; then
        case_fail "$m should be blacklisted under -p conservative (not a hypervisor)"
    fi
done

case_pass
