#!/bin/sh
# Case: the hypervisor profile keeps the virtualization and SDN modules a
# hypervisor creates on demand, AND inherits the whole netfilter set from
# the firewall profile.
#
# Two things are asserted because they are two separate promises:
#
#   1. Virtualization and SDN names are kept. A VXLAN zone, a VRF for an
#      EVPN zone, an OVS bridge, a macvtap NIC or a VM started with PCI
#      passthrough all load modules at the moment the operator configures
#      them, long after the lockdown ran.
#   2. The netfilter toolkit is still kept. BASELINE_HYPERVISOR inherits
#      BASELINE_FIREWALL rather than BASELINE_CONSERVATIVE, because both
#      Proxmox (firewall and SDN drive nftables/iptables/ebtables/ipset)
#      and XCP-ng (its stock dom0 loads ip_tables, iptable_filter,
#      ipt_REJECT, xt_conntrack, xt_multiport, nf_conntrack, nf_nat) do
#      packet filtering as part of the job. If that inheritance is ever
#      changed to conservative, gh #16 comes back on every hypervisor.
#
# The conservative arm is the discriminating control for both halves.
set -eu

CASE_NAME=hypervisor-profile-keeps-sdn-virt-and-netfilter
export CASE_NAME

# shellcheck source=tests/lib/case-env.sh disable=SC1091
. "$(dirname "$0")/../lib/case-env.sh"
# shellcheck source=tests/lib/case-tree.sh disable=SC1091
. "$REPO_ROOT/tests/lib/case-tree.sh"
# shellcheck source=tests/lib/assert.sh disable=SC1091
. "$REPO_ROOT/tests/lib/assert.sh"

trap 'rm -rf "$CASE_TMP"' EXIT INT HUP TERM

# Virtualization + SDN names, plus one netfilter name to prove the firewall
# inheritance. xen_blkback covers the Xen dom0 case (modular on Debian-based
# Xen hosts, compiled in on XCP-ng, so inert there rather than wrong).
VIRT_SDN="vhost_net vfio_pci xen_blkback vxlan geneve vrf openvswitch macvtap"
NETFILTER="xt_recent ip_vs"

VDIR="$MODULEJAIL_MODULES_ROOT/$MODULEJAIL_KVER/kernel/drivers/virt-test"
mkdir -p "$VDIR"
for m in $VIRT_SDN $NETFILTER; do
    touch "$VDIR/$m.ko.zst"
done

# --- hypervisor: virt, SDN and netfilter MUST all be kept ---
HYP=$CASE_TMP/hypervisor.conf
"$MODULEJAIL_BIN" -p hypervisor -o "$HYP" > "$CASE_TMP/h.out" 2> "$CASE_TMP/h.err" || \
    case_fail "modulejail -p hypervisor exited $? (expected 0); stderr=$(cat "$CASE_TMP/h.err")"
for m in $VIRT_SDN; do
    if grep -qE "^install $m " "$HYP"; then
        case_fail "$m should be kept under -p hypervisor (virtualization/SDN)"
    fi
done
for m in $NETFILTER; do
    if grep -qE "^install $m " "$HYP"; then
        case_fail "$m should be kept under -p hypervisor (inherits the firewall netfilter set)"
    fi
done
if ! grep -qE '^install dummy_[0-9]+ ' "$HYP"; then
    case_fail "no dummy_* module blacklisted under -p hypervisor; pipeline did not run"
fi

# --- conservative: all of them MUST be blacklisted (control) ---
CONS=$CASE_TMP/conservative.conf
"$MODULEJAIL_BIN" -p conservative -o "$CONS" > "$CASE_TMP/c.out" 2> "$CASE_TMP/c.err" || \
    case_fail "modulejail -p conservative exited $? (expected 0); stderr=$(cat "$CASE_TMP/c.err")"
for m in $VIRT_SDN $NETFILTER; do
    if ! grep -qE "^install $m " "$CONS"; then
        case_fail "$m should be blacklisted under -p conservative (plain server)"
    fi
done

# --- an unknown profile name is still rejected (guards the case arm) ---
if "$MODULEJAIL_BIN" -p hypervizor -o "$CASE_TMP/typo.conf" \
        > "$CASE_TMP/t.out" 2> "$CASE_TMP/t.err"; then
    case_fail "a misspelled profile was accepted; -p validation is too loose"
fi
assert_grep 'unknown profile: hypervizor' "$CASE_TMP/t.err" typo-rejected
assert_grep 'hypervisor' "$CASE_TMP/t.err" typo-lists-hypervisor

case_pass
