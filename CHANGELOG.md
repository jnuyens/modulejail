# Changelog

All notable changes to ModuleJail are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **RPM builds run the host-local regression suite in `%check`** by
  default, without network access or a container runtime. `--without tests`
  disables the suite and its test-only build dependencies. Man-page linting
  runs when `mandoc` is available and skips otherwise.

- **The generated file now records which whitelist it read** (GitHub
  Issue #35, reported by @richarddribeiro). A new `# whitelist:` header
  line gives the path and the number of names contributed, or `none`:

  ```
  # whitelist: /etc/modulejail/whitelist.conf (12 names)
  # whitelist: none
  ```

  The reporter's whitelist was at a path modulejail does not read, so it
  was never applied and every module on it was blacklisted. Nothing in
  the output said so: the `info: using default whitelist file` line only
  appears when the file is found, so "no whitelist configured" and "your
  whitelist is somewhere I do not read" produced identical results. The
  header answers that question in the artifact itself, which is what an
  operator inspects when a module they expected to keep is blocked.

  A file that exists but contributes nothing reads as `(0 names)`, which
  is worth distinguishing from `none`. The header grows from 8 lines to
  9; the policy content is unchanged, and so is the fingerprint, which
  has always hashed the whitelist contents. The field sits below the
  fingerprint because the container and SSH fixture matrices pin
  `# modulejail VERSION` at line 1 and `# fingerprint:` at line 5 as a
  cross-distro stability contract, so later fields go after line 5.

### Fixed

- **`scripts/release.sh` published a release with a missing package instead
  of stopping.** An unreachable `.deb` or `.rpm` build host was a warning,
  so the ceremony carried on to create the GitHub release, while step 1 had
  already bumped the README install URL for the artifact that was never
  built. v1.6.4 shipped that way: the documented `.rpm` download returned
  404 until the package was built and uploaded by hand. An unreachable
  build host is now a hard error naming `--from-step 5` to resume and
  `--skip-deb` / `--skip-rpm` for a deliberately package-less release.

  The underlying cause was the two halves of step 0 working against each
  other: the real-kernel VM gate powers its default-off test VMs back down
  when it finishes, and one of them is the `.rpm` build host, so it was
  shut down between passing the gate and reaching the build. release.sh now
  exports `MJ_RELEASE_BUILD_HOSTS` before calling the gate, for the gate to
  leave those hosts up, and calls it back with `--shutdown-build-hosts`
  once the builds are done so nothing is left running.

### Docs

- **README documents the Fedora and EPEL packages** (reported by
  [@jmflinuxtx](https://github.com/jmflinuxtx) in PR #37). modulejail is
  in the official Fedora repositories and in EPEL 9 and 10, so
  `sudo dnf install modulejail` works on Fedora and on RHEL, Rocky and
  AlmaLinux 9 and 10 with `epel-release` enabled. The README only ever
  offered the `.rpm` from the GitHub release page for those hosts. New
  "Fedora, RHEL and EPEL" section, parallel to the existing Debian and
  Ubuntu one, with the same caveat that the distro version trails
  upstream.

## [1.6.4] - 2026-12-09

### Added

- **New `hypervisor` baseline profile** for virtualization hosts: Proxmox
  VE, XCP-ng, and Debian or Ubuntu based Xen and plain KVM hosts. Firewall
  plus 180 virtualization, SDN and storage-backend names, 484 in total.
  Covers KVM, vhost and VFIO passthrough, the Xen dom0 backends, bridges,
  bonds, VLAN, VRF, Open vSwitch, VXLAN, GENEVE and GRE tunnels,
  WireGuard, traffic-shaping qdiscs, and the storage backends a hypervisor
  can be configured to use: Ceph and RBD, the iSCSI initiator and the LIO
  target, NFS, SMB, ZFS, DRBD, FUSE, multipath with its path selectors and
  SCSI device handlers, device-mapper thin provisioning, md RAID, NVMe over
  fabrics, the RDMA stack, FC and SAS HBAs, and watchdog plus IPMI for HA
  fencing.

  The problem it solves: a hypervisor's backends load on *configuration*,
  not at boot. A Proxmox node with no iSCSI storage defined has no
  `iscsi_tcp` loaded, so `-p conservative` blacklists it, and the SR
  attach fails the day an operator adds an iSCSI target in the GUI. The
  same holds for an NFS or SMB share, a new Ceph pool, a VXLAN or EVPN
  zone, and a VM started with PCI passthrough.

  It inherits `firewall` rather than `conservative` because both platforms
  do packet filtering as part of the job: Proxmox's firewall and SDN drive
  nftables/iptables/ebtables/ipset, and XCP-ng's stock dom0 loads
  `ip_tables`, `iptable_filter`, `ipt_REJECT`, `xt_conntrack`,
  `xt_multiport`, `nf_conntrack` and `nf_nat`. So issue #16's
  autoload-on-first-rule problem applies to hypervisors in full.

  Measured on real hosts rather than assembled from documentation: Proxmox
  VE 9.3.1 (kernel 7.3.6-1-pve, two hosts) and an XCP-ng 8.3.0 dom0
  (kernel 4.19.0+1), with each backend's dependency closure taken by
  loading it and diffing `/proc/modules`. That caught names a reading of
  the docs would have missed, among them `iommufd` under vfio, `grace`
  under nfs, `tunnel4`/`tunnel6` under sit and ip6_tunnel, `psample` under
  openvswitch, `lru_cache` under drbd, `uio` under target_core_user,
  `nvme_keyring` under nvme_tcp, and the `async_*` family under raid456.
  On both platforms `-p conservative` blacklists 15 of 19 probed backends
  and `-p hypervisor` blacklists none.

  One profile serves both platforms because a name absent from the running
  kernel's module tree can never appear in the blacklist: the blacklist is
  `universe - keep` and the universe is the module tree. The Xen backends
  (modular on Debian, compiled into XCP-ng's kernel), `nvme_tcp` and
  `vfio_pci` (absent on 4.19), and the `fscache` / `netfs` split between
  the two kernels are each inert on the platform that lacks them.

  Two entries widen the threat model on purpose and are documented as such
  in `docs/DEFENSE-IN-DEPTH.md`: the network filesystems (`ceph`, `cifs`,
  `nfs*`), excluded from every other baseline as a leading
  unprivileged-to-root class but a hypervisor's whole purpose, and `sctp`,
  kept because corosync-knet can be configured with an SCTP transport and
  a node locked down before corosync starts would otherwise lose cluster
  transport. Operators who do not accept those should use `-p firewall`
  with a whitelist file naming only the backends they run.

  Fixtures: `hypervisor-profile-keeps-storage-backends.sh` and
  `hypervisor-profile-keeps-sdn-virt-and-netfilter.sh`, each with a
  `conservative` control arm so the keep is always proving something.

- **`-o -` writes the blacklist to stdout and touches no files**
  (asked for in GitHub issue #34). Intended for configuration management
  systems that want to own `/etc/modprobe.d` themselves. stdout carries the
  blacklist and nothing else: the run summary, the `--output-format`
  machine summary and the composed `--install-initramfs-hook` progress
  lines all move to stderr while it is active, so `modulejail -o -
  2>/dev/null` yields exactly the bytes a `modprobe.d` file would contain.
  `--quiet` silences the summary but never the blacklist, since the
  blacklist is the requested output rather than a diagnostic. Needs no
  root, because nothing is written. Output is identical to `-o PATH` apart
  from the `# invocation:` line; the `# fingerprint:` line matches across
  both, so a diff-before-rewrite workflow is stable.

  `-o -` deliberately skips the atomic write path, so redirecting it into
  `/etc/modprobe.d` is unsafe: the shell truncates the target before
  modulejail starts, so modprobe can read an empty or partial policy
  mid-run, and a failed run leaves the file truncated. `-o PATH` keeps the
  temp-file-plus-rename behaviour.

- **`-o -` refuses to be redirected into a `modprobe.d` file**, rather than
  only documenting that it is unsafe. When stdout is a regular file whose
  resolved path has a `modprobe.d` component, modulejail exits 73
  (`EX_CANTCREAT`) and names the `-o PATH` form to use instead. Pipes,
  terminals, `/dev/null` and staging files anywhere else are untouched, so
  the configuration-management use case the flag exists for never trips it,
  and there is no override flag because `-o PATH` already does that job
  safely. The refusal cannot undo the truncation, which the shell performs
  before modulejail is started; it turns a silent race that repeats on
  every run into an immediate error. The check needs `/proc` and
  `readlink` and fails open without them, since it is a usability guard
  rather than a security boundary.

### Fixed

- **modulejail(8) listed the profiles as
  `{minimal|conservative|desktop|none}`** in both the OPTIONS synopsis and
  the `--output-format` schema block, omitting `firewall`, which shipped
  in v1.6.1. Both now list all five.
- **The three `--install-initramfs-hook --dry-run` fixtures failed on any
  host that already had a modulejail hook installed.** They asserted the
  hook file was absent rather than unchanged, so a packaged install (the
  `.rpm` ships the dracut module, the `.deb` postinst creates the
  initramfs-tools hook) made them fail even though the dry run had
  correctly written nothing. They now compare a `sha256sum` of the
  sentinel path before and after, which is what the cases were always
  meant to test. Reported in the RPM `%check` work in PR #37, which had
  to exclude the dracut case because of it.
- **The update-check notices now print to stderr** (GitHub issue #34).
  The three "a newer release is available" lines went to stdout, while the
  sibling "no curl/wget in PATH" notice in the same function already used
  stderr and the function's own contract comment claimed stderr. The split
  polluted stdout for anything reading modulejail in a pipeline, and made
  the stream routing look inverted to anyone capturing a `--dry-run`
  preview. Callers that relied on parsing the notices from stdout need to
  read stderr instead.

### Notes

- `--dry-run` continues to render its preview to stderr. That predates
  `-o -` and is kept as-is so existing `--dry-run 2>capture` workarounds in
  the field keep working; `-o -` is now the supported way to get the
  blacklist on a stream.

## [1.6.3] - 2026-10-20

### Added

- **`--destdir DIR` and `--initramfs-builder NAME` for package builds**
  (asked for in the Fedora package review, bug 2541665). With
  `--install-initramfs-hook`, these write the strip hook into a staging
  root such as `%{buildroot}`, so a distro package can own the hook in its
  file list instead of creating unowned files from `%post`. No root needed,
  no host detection, and none of the host-only steps (ostree skip, rebuild
  advice, legacy pacman trigger cleanup). `--destdir` requires
  `--initramfs-builder` and rejects `--uninstall-initramfs-hook` and
  blacklist generation flags. The upstream RPM spec now uses it:
  `/usr/lib/dracut/modules.d/99modulejail-strip/` is a packaged file, and
  the `%post` / `%preun` hook calls are gone. `--initramfs-builder` also
  works on its own to override detection. Fixture:
  `install-initramfs-hook-destdir.sh`.
- **Build-time switch to ship with the update check off.** Distro packages
  update through the package manager, so the post-run GitHub lookup is
  noise there. Packagers run
  `sed -i 's/^UPDATE_CHECK_DEFAULT=1$/UPDATE_CHECK_DEFAULT=0/' modulejail`
  at build time. `MODULEJAIL_NO_UPDATE_CHECK` keeps working per run on
  builds that leave it on. Fixture: `update-check-build-switch.sh` (also
  checks that the documented sed line changes exactly one line).
- **modulejail(8) now documents the initramfs hook flags**, which it had
  never covered.

### Changed

- **`--install-initramfs-hook` skips cleanly on ostree / immutable systems**
  (Fedora Silverblue, Kinoite, CoreOS, bootc; prompted by @richarddribeiro's
  Silverblue question in #33). It used to fail with a raw `Read-only file
  system` error trying to write a dracut module under the immutable `/usr`.
  Now it detects `/run/ostree-booted` and skips with an explanation, returning
  0 (important for the packaged post-install, which runs the flag
  automatically). The skip is safe because the hook is unnecessary there:
  verified on Silverblue 45 that the initramfs is image-provided and never
  includes `/etc/modprobe.d`, even with host-local regeneration
  (`rpm-ostree initramfs --enable`) turned on, so the gh #19
  upgrade-then-stale trap the hook guards against does not exist. modulejail's
  core function is unaffected: it writes the blacklist to the writable `/etc`
  and `modprobe` honors it normally. Fixture: `ostree-initramfs-hook-skip.sh`.

### Docs

- **`docs/DEFENSE-IN-DEPTH.md`: worked example for the October 2026 CVE
  batch.** Sorts the eleven kernel CVEs NVD published on 2026-10-18 into
  the autoload tiers: two reachable by an unprivileged user (RDS,
  CVE-2026-98560; `act_ct` via user namespaces, CVE-2026-98441), six that
  need hardware or root, and three in built-in code that ModuleJail cannot
  touch. Also adds the `tc` autoload path (`act_*`, `cls_*`, `sch_*` over
  rtnetlink) to the Tier 6 table.

## [1.6.2] - 2026-09-16

### Changed

- **mkinitcpio: strip the blacklist in the distro's single build** (root cause
  diagnosed by @tjmnmk, #29). `--install-initramfs-hook` no longer installs a
  separate pacman trigger that ran a second full `mkinitcpio -P` after the
  distro's own kernel-install rebuild. Instead it drops
  `HOOKS+=(modulejail-strip)` into `/etc/mkinitcpio.conf.d/`, so the strip hook
  runs inside the distro's single build. This removes the wasted second build
  and the brief window where the freshly written initramfs still carried the
  blacklist, bringing Arch in line with dracut and initramfs-tools, which
  already participate in one build. Reinstalling over an older version removes
  the legacy `95-modulejail-strip.hook` trigger, and `--uninstall-initramfs-hook`
  cleans up the new drop-in. Requires mkinitcpio 31+ (for `conf.d` drop-ins);
  older versions get a warning to add the hook to `HOOKS` by hand. Verified on a
  live Arch host (mkinitcpio 41): one build, the strip hook runs, and the
  blacklist is absent from the generated image.

## [1.6.1] - 2026-08-27

### Added

- **`firewall` profile** (prompted by @teou1's `xt_recent` report in #16). A
  fourth built-in profile: conservative plus the whole netfilter toolkit
  (roughly 240 modules across `iptables`/`nftables`/`ipset`/IPVS/`ebtables`
  match, target, and helper families). Netfilter match/target modules autoload
  on demand when a rule first references them, so a firewall host whose full
  rule set is not active when modulejail runs would otherwise get them
  blacklisted and a later rule would fail to load. `-p firewall` keeps the
  subsystem so no rule can be broken; marginal attack surface is low because
  these modules are reachable only with `CAP_NET_ADMIN` (rule installation),
  outside the unprivileged-to-root threat model. Profiles are not cumulative,
  so desktop hosts that also firewall can instead add the same set via the new
  `examples/whitelist-firewall.conf` drop-in (`-p desktop --whitelist-file
  examples/whitelist-firewall.conf`). Fixture:
  `firewall-profile-keeps-netfilter.sh`.

## [1.6.0] - 2026-08-18

### Added

- **`--warn-only` permissive audit mode** (requested by @eamathw, #30). Emits
  install lines that log a `would-block: <module>` event to syslog (tag
  `modulejail`) and then load the module anyway via
  `modprobe --ignore-install <module>`. The `--ignore-install` flag performs
  the real `insmod` and also stops `modprobe` re-entering the same install
  directive (no recursion). Nothing is blocked, so operators can trial a
  profile on an unfamiliar host and read the log to see exactly what an
  enforcing run would block before committing. Requires `/usr/bin/logger` and
  an executable `modprobe` (searched at `/usr/sbin/modprobe` then
  `/sbin/modprobe`, stamped absolute into each line because `modprobe` runs
  the install command under a minimal `PATH`). Mutually exclusive with `-f` /
  `--fail-on-module-load` and `--no-syslog-logging`; composes with
  `--verbose-logging` (the enriched `would-block:` line keeps the caller's
  ppid/loginuid/pcomm/pexe context). Not yet wired up on NixOS. Verified
  end-to-end on a live 6.12 kernel: the module loads, the audit event reaches
  the journal, and no recursion occurs.

## [1.5.2] - 2026-08-08

### Fixed

- **`--dry-run` no longer requires write access to the output directory**
  (reported by @elelaysh, #28). The #25 revert of #24 dropped the `DRY_RUN`
  guard on the output-target pre-flight but left its comment, so an
  unprivileged `modulejail --dry-run` got `cannot write to /etc/modprobe.d`
  instead of the preview. The whole output-target block (writability, plus
  the directory / symlink / trailing-slash safety checks, all of which guard
  a write that a preview never performs) is now skipped on `--dry-run`. Real
  runs are unchanged.

## [1.5.1] - 2026-08-01

### Added

- **Desktop profile keeps `uhid`** (reported by @teou1 via #16; a Manjaro
  forum user's Bluetooth Logitech M525 mouse stopped working). BlueZ creates
  Bluetooth mice and keyboards as input devices through `/dev/uhid`, so BT HID
  needs `uhid` loaded; when no BT input device was connected at run time it
  got blacklisted. It joins `BASELINE_DESKTOP` (next to the Bluetooth stack),
  NOT conservative: Bluetooth input is a desktop concern, and `uhid` is not a
  `modules.dep` dependency of the bluetooth modules (BlueZ opens `/dev/uhid`
  from userspace on demand), so transitive-closure resolution would not catch
  it.

## [1.5.0] - 2026-07-29

Initial NixOS support (#22 by @DasGruene) plus install-line enforcement
parity on the NixOS path.

### Changed

- **`--install-initramfs-hook` composes with generation** (reported by
  @richarddribeiro, #27): combined with generation flags (`-p`, `-o`,
  `--whitelist-file`, ...) it now FIRST regenerates the blacklist with those
  settings and THEN installs the hook, in one run. Previously the hook flag
  was a standalone action that exited before generation, so
  `modulejail -p desktop --install-initramfs-hook` silently ignored the
  profile and whitelist. A bare `modulejail --install-initramfs-hook` (the
  packaged postinst path) stays hook-only, so a package install/upgrade never
  regenerates the blacklist on a non-steady-state host.

### Added

- **Desktop profile keeps the mainstream removable-encryption modules**
  (reported by Michael Hiltz): `sha512_generic`, `essiv`, and
  `dm_integrity` join `BASELINE_DESKTOP`. The aes/xts/sha256/dm_crypt
  core was already inherited from `BASELINE_CONSERVATIVE`, so a standard
  aes-xts LUKS drive already opened; these three close the remaining
  mainstream cases (sha512 hash, LUKS1 essiv IV, LUKS2 authenticated
  volumes) so an external encrypted drive that is locked when modulejail
  runs still opens after a reboot on laptops/workstations. Exotic
  disk-encryption modes (serpent, twofish, hctr2, adiantum, ...) remain
  whitelist-only by policy; add the specific name to `WHITELIST` or
  `/etc/modulejail/whitelist.conf`.
- **"The Golden Rule" section in the README** plus an `[!IMPORTANT]`
  callout in Quickstart: enable everything you need first, then run
  ModuleJail; if you forget something, remove the blacklist, add the
  functionality, and run it again (no reboot).
- **`examples/whitelist-encryption.conf`**: a trimmable drop-in keep-set
  for hosts that open encrypted removable drives which are locked when
  ModuleJail runs.
- **`SECURITY.md` disclosure policy**: private vulnerability reporting via
  GitHub, with the in-scope failure classes named (fails-open,
  integrity/supply-chain, local exploitation of the tool) and boot breakage
  routed to the normal issue tracker.
- **NixOS detection and Nix-expression output** (#22, @DasGruene): the
  script auto-detects NixOS via `/run/booted-system`, `/run/current-system`,
  or `/etc/os-release` and emits a Nix module instead of a
  `modprobe.d`-style file. Default output path on NixOS is
  `/etc/nixos/modulejail-blacklist.nix`.
- **NixOS install-line enforcement**: the generated module now emits
  `boot.extraModprobeConfig` with the same `install <name> /bin/sh -c
  '<logger> -t modulejail "blocked: <name>" 2>/dev/null; exit 0'` lines
  modulejail emits on `modprobe.d`-based distros, alongside
  `boot.blacklistedKernelModules`. This closes two gaps versus blacklist-only:
  explicit `modprobe <name>` and direct-name `request_module()` are now
  blocked (not just alias-resolution autoload), and every blocked load
  attempt produces a `journalctl -t modulejail` event. The NixOS logger
  path defaults to `/run/current-system/sw/bin/logger`; override at
  generation time with `MODULEJAIL_LOGGER_PATH`.
- **Nix flake packaging**: a root `flake.nix` exposes `packages.default`,
  `apps.default` (`nix run github:jnuyens/modulejail`), a shellcheck +
  build `checks.default`, and a dev shell. The tool is wrapped with its
  runtime dependencies for minimal-host correctness. A non-required `nix`
  CI job runs `nix flake check`.

## [1.4.3] - 2026-06-20

Bug-fix release for a man page lint warning. RHEL / Arch / Debian /
Ubuntu users get the same script; only the rendered `man 8 modulejail`
output is affected.

### Fixed

- Man page used the non-portable `.URL` macro (from the `www.tmac`
  groff extension, not loaded by default in Debian's groff pipeline).
  Replaced with the standard `.UR` / `.UE` pair from the `man` macro
  set. Catches the lintian warning Jérémy Lal saw during the Debian
  package build:
  ```
  W: modulejail: groff-message troff:<standard input>:569:
     warning: name 'URL' not defined (possibly missing space after 'UR')
     [usr/share/man/man8/modulejail.8.gz:1]
  ```
  Diagnosed and patch suggested by
  [@kapouer](https://github.com/kapouer) in
  [#23](https://github.com/jnuyens/modulejail/issues/23).

### Added

- New host-local test case `manpage-no-groff-warnings.sh` that
  renders `man/modulejail.8.in` with placeholder version/date,
  runs `mandoc -T lint`, and fails on any `ERROR` / `WARNING` /
  `UNSUPP` diagnostic. Catches this class of bug pre-tag, so future
  groff additions to the man page (e.g. another non-portable macro)
  block the release ceremony at step 0 rather than landing in a
  shipped tarball. Skips with exit code 77 (autoconf/TAP "skip")
  when mandoc is not on the host; macOS, Debian, Arch, and Rocky
  all ship it in their base or as a tiny dependency.

## [1.4.2] - 2026-06-20

Bug-fix release for the Arch / mkinitcpio strip-hook invocation
pattern. The dracut (RHEL family) and initramfs-tools (Debian /
Ubuntu) paths are unaffected.

### Fixed

- mkinitcpio strip-hook invocation: v1.4.0 and v1.4.1 installed the
  `modulejail-strip` install hook correctly and registered a pacman
  post-transaction trigger, but every callsite used the
  `mkinitcpio -A modulejail-strip -P` pattern, which silently
  no-ops. When `-P` regenerates presets it re-execs `mkinitcpio`
  per preset with a reduced argument set that does NOT inherit
  `-A`, so the strip hook was never added to the build for the
  per-preset run, and the resulting initramfs still contained
  `/etc/modprobe.d/modulejail-blacklist.conf`. Replaced with the
  correct `mkinitcpio -P -- -A modulejail-strip` pattern (the `--`
  forwards the `-A modulejail-strip` argument through the per-preset
  re-exec). Affects three callsites in the script:
  - pacman post-transaction trigger
    (`/usr/share/libalpm/hooks/95-modulejail-strip.hook`)
  - operator-facing one-liner printed by
    `modulejail --install-initramfs-hook`
  - `--install-initramfs-hook --dry-run` output

  Diagnosed by [@welwood08](https://github.com/welwood08) in
  [#19](https://github.com/jnuyens/modulejail/issues/19) using
  `SHELLOPTS=xtrace` on a live Arch host. Verified end-to-end clean
  on Rocky Linux 10.2 (dracut path) the same day to confirm the
  bug is mkinitcpio-specific and the dracut path needs no change.

### Operator notes

- **Arch users who installed v1.4.0 or v1.4.1**: the pacman
  post-transaction trigger has been silently no-op'ing on every
  kernel install / upgrade. Upgrade to v1.4.2, then run once:
  ```sh
  sudo mkinitcpio -P -- -A modulejail-strip
  sudo lsinitcpio /boot/initramfs-$(uname -r).img | grep modulejail-blacklist
  ```
  The second line should be empty after the rebuild. Subsequent
  kernel installs are auto-clean.

- **RHEL / Debian users**: no action required; the dracut and
  initramfs-tools paths were never affected by this bug.

- The post-install `%post` / `postinst` / `post_install` scripts
  still deliberately do NOT run a full `dracut --force --regenerate-all`
  / `update-initramfs -u -k all` / `mkinitcpio -P` because of the
  wall-clock cost during a package upgrade and the lack of
  in-the-wild reports of stale-baked initramfs damage. The operator
  recovery path documented in
  [#19](https://github.com/jnuyens/modulejail/issues/19) covers
  upgrade-from-v1.3 cases where someone suspects their existing
  initramfs may still contain a baked-in blacklist.

## [1.4.1] - 2026-06-08

Regression hotfix for the v1.4.0 desktop-profile SD card addition on
bleeding-edge kernels.

### Fixed

- `rpmb_core` added to `BASELINE_DESKTOP`
  ([#16](https://github.com/jnuyens/modulejail/issues/16), @fonic).
  Between kernel 6.12 and 7.0 the RPMB (Replay Protected Memory Block)
  code was split out of `mmc_core` into its own module. On kernels
  with the split (Arch current, Fedora rawhide, openSUSE Tumbleweed,
  Cachy / Liquorix variants, anyone tracking mainline), `mmc_block`
  declares a hard `depends: mmc_core,rpmb-core` and fails to load with
  missing-symbol errors if `rpmb-core` is in the blacklist.
  v1.4.0's `mmc_core` + `mmc_block` desktop-profile addition therefore
  fixed SD card readers on stable LTS kernels (Debian 13.4 with 6.12,
  Rocky 9.7 with 5.14) but regressed them on 7.0+ kernels. v1.4.1
  closes the gap: `rpmb_core` joins the desktop baseline, and the
  filename normalization the script already does for the underscore
  vs hyphen variance ("rpmb-core" vs "rpmb_core") covers every kernel
  build convention. On older kernels where the module doesn't exist
  separately, listing it is a harmless no-op.

### Credit

- @fonic ([#16](https://github.com/jnuyens/modulejail/issues/16)) for
  the cross-kernel `modinfo mmc_block` diagnosis - this would have
  shipped silently broken on every Arch / Fedora-rawhide / Tumbleweed
  desktop install otherwise.

## [1.4.0] - 2026-06-07

Feature release. Three operator-reported requests close together,
plus the packaging and docs that make them safe to fleet-deploy.

### Added

- `--install-initramfs-hook` / `--uninstall-initramfs-hook`
  ([#19](https://github.com/jnuyens/modulejail/issues/19)). Detects
  the active initramfs builder on the host (dracut on RHEL/Rocky/
  Fedora; initramfs-tools on Debian/Ubuntu; mkinitcpio on Arch) and
  installs a small per-distro hook that strips
  `/etc/modprobe.d/modulejail-blacklist.conf` from rebuilt initramfs
  cpios. Closes the upgrade-then-stale-blacklist class of bug where
  a kernel-package upgrade bakes the modulejail blacklist into the
  new kernel's initramfs and subsequent on-disk edits or full
  revocation do not take effect at early boot. Reported by
  @sometimegithubuser on Rocky Linux 10.2; reproduced independently
  on Rocky 9.7, Debian 13.4, and Arch (kernel 7.0.9). Prints the
  operator-runnable rebuild command after writing the hook; does
  NOT auto-rebuild the initramfs (sysadmin discipline replaces tool
  guardrails). Pair with `--dry-run` to preview the file path that
  would be written. Requires root.
- `--self-update` ([#20](https://github.com/jnuyens/modulejail/issues/20)).
  Fetches the latest stable tag from the GitHub releases API,
  downloads the matching script, splices the operator-edited
  `SYSADMIN WHITELIST` region (marker-bracketed) from the current
  script into the downloaded one, and atomically replaces the
  running script. Default behavior prompts interactively for
  confirmation; `-y` / `--yes` skips the prompt; non-tty invocation
  without `--yes` refuses with exit code 64 (cron / postinst /
  systemd-run must pass `--yes` explicitly). `--dry-run` previews
  the SHA-256 of the downloaded bytes, the splice status, and the
  target path without touching anything. Detects packaged installs
  (`dpkg-query -S` / `rpm -qf` / `pacman -Qo`) and prints a warning
  that `apt upgrade` / `dnf upgrade` / `pacman -Syu` is preferred on
  packaged hosts. External whitelist files (`--whitelist-file PATH`
  or the default `/etc/modulejail/whitelist.conf`) are not read or
  touched. Requires `curl` or `wget`. Requested by @Bundy01.
- `mmc_core` + `mmc_block` to `BASELINE_DESKTOP`
  ([#16](https://github.com/jnuyens/modulejail/issues/16)). SD card
  readers on laptops and workstations no longer need a manual
  whitelist entry to work after a modulejail run. Requested by
  @fonic.
- `MODULEJAIL_INITRAMFS_BUILDER` test-only environment variable
  (analogous to `MODULEJAIL_LOGGER_PATH`, `MODULEJAIL_PROC_MODULES`)
  forcing the initramfs builder detection in the dry-run-mode tests.
- `-y` short alias for `--yes`.
- PATH augmentation at script start (`/usr/sbin`, `/sbin` appended
  if absent) so non-root callers running `--install-initramfs-hook
  --dry-run` find `update-initramfs` on Debian and `dracut` on RHEL
  family (both binaries live under `/usr/sbin/`, which is omitted
  from the default non-root PATH on those distros).

### Changed

- `parse_whitelist_file` now refuses files whose owner is neither
  root (uid 0) nor the invoking user. A non-root owner can write to
  a 0600 file, which would let them inject WHITELIST entries that
  modulejail (running as root) trusts. The error message includes
  `sudo chown root:root <path>` with the actual file path. The
  existing group/world-writable check is unchanged but its error
  message now prefixes the fix with `sudo`.
- README tagline and "Explicit limitations" wording dropped the
  absolute "no initramfs changes" claim; initramfs handling is now
  opt-in via `--install-initramfs-hook` and automatic on packaged
  installs.

### Packaging

- `.deb`: `DEBIAN/postinst` calls `modulejail --install-initramfs-hook`
  on configure; `DEBIAN/prerm` calls `--uninstall-initramfs-hook` on
  remove/deconfigure (skipped on upgrade). Both best-effort: failures
  warn but do not abort the dpkg transaction.
- `.rpm`: `%post` and `%preun` scriptlets call the same flags; the
  uninstall scriptlet is guarded by `$1 == 0` so it runs only on full
  uninstall, not on upgrade.
- AUR: new `modulejail.install` pacman `.install` file with
  `post_install` / `post_upgrade` / `pre_remove` functions calling
  the same `--install`/`--uninstall-initramfs-hook` flags. PKGBUILD
  `install=$pkgname.install` directive added; `optdepends` extended
  with `mkinitcpio` and `curl`. `scripts/publish-aur.sh` ships
  `modulejail.install` to the AUR repo on next publish.
- All packaging paths share one source of truth for hook content:
  the heredocs inside the modulejail script itself.

### Docs

- New `docs/DEFENSE-IN-DEPTH.md` section "Where ModuleJail's policy
  applies (and where it does not)" explaining the threat-model
  argument behind stripping the modulejail blacklist from the
  initramfs: no unprivileged attacker exists during the initrd
  phase, so the defense gain of "keep blacklist active in initramfs"
  is zero, while the cost is a real boot-bricking risk on kernel-
  upgrade-driven module rename (`mpt2sas` -> `mpi3mr` on some LSI
  controllers, similar drift on some Adaptec / network / nvme-
  fabrics drivers). Promised to Jérémy Lal during the v1.4 packaging
  consultation.
- README options reference table extended with `--install-initramfs-
  hook`, `--uninstall-initramfs-hook`, `--self-update`, and `-y` /
  `--yes`. `--whitelist-file` row updated to mention the root-or-
  current-uid ownership requirement.

### Credit

- @sometimegithubuser
  ([#19](https://github.com/jnuyens/modulejail/issues/19)) for the
  Rocky Linux 10.2 upgrade-stale-blacklist bug report and the
  `lsinitrd` confirmation that pinned down the dracut bake-
  blacklist-into-cpio behavior.
- @Bundy01
  ([#20](https://github.com/jnuyens/modulejail/issues/20)) for the
  `--self-update` feature request.
- @fonic ([#16](https://github.com/jnuyens/modulejail/issues/16))
  for the SD card reader desktop-profile addition request.
- Jérémy Lal (@kapouer) for the Debian packaging consultation that
  motivated the threat-model section in `docs/DEFENSE-IN-DEPTH.md`.
- Adam Bambuch (@tjmnmk) for co-maintaining `modulejail-git` on AUR.

## [1.3.6] - 2026-05-30

Hotfix release. A third bug in v1.3.5's `--verbose-logging` install
line, caught and root-caused by @retry-the-user in
[issue #18](https://github.com/jnuyens/modulejail/issues/18) within
two hours of v1.3.5 shipping. Default (non-verbose) install-line
form unchanged; v1.1.4 byte-identical contract preserved.

### Fixed

- `--verbose-logging` install-line emitted bare `\001-\010\013-\037\177`
  as the tr `-d` argument and bare `\0` as the second tr's first
  argument. modprobe's libkmod config parser processes `\\` → `\` on
  the install command BEFORE it reaches the shell, so the bare
  backslash-octal sequences were collapsed to digit strings (`\001`
  → `001`). tr then saw `001-010013-037177` as its argument and
  rejected the `1-0` substring as a reverse-collating range
  (`tr: range-endpoints of '1-0' are in reverse collating sequence
  order`). The pipe failed, `pexe=` ended up empty, and the syslog
  entry was incomplete. **Fix:** double the backslashes in the
  emitted install-line text. `\\001` in the file → modprobe collapses
  to `\001` → shell passes `\001` to tr → tr parses as octal NUL
  byte 1, as intended. Same for `\\010`, `\\013`, `\\037`, `\\177`,
  and `\\0`. Verified end-to-end on Ubuntu 24.04 with kmod 31: the
  resulting syslog line shows the expected `ppid=$N pcomm=modprobe
  loginuid=$M pexe=modprobe $args`.

### Credit

@retry-the-user in
[issue #18](https://github.com/jnuyens/modulejail/issues/18) for the
real-time test of v1.3.5, the `tr: range-endpoints of '1-0'` error
report, and the diagnosis that backslash doubling was the right fix.

### Notes

- v1.3.4 and v1.3.5 had related issues in the verbose-logging
  install line; v1.3.6 is the first version with `--verbose-logging`
  that actually emits correct syslog entries on a stock Linux host
  with modprobe + GNU coreutils tr. Operators on either v1.3.4 or
  v1.3.5 using `--verbose-logging` should upgrade. Operators not
  using `--verbose-logging` see no behavior difference (the default
  install line is byte-identical across the v1.3.4→v1.3.6 patches).

## [1.3.5] - 2026-05-30

Hotfix release. Two bugs in v1.3.4's `--verbose-logging` install line,
both caught by @retry-the-user in
[issue #18](https://github.com/jnuyens/modulejail/issues/18) within
hours of v1.3.4 shipping. v1.1.4 byte-identical install-line body
preserved under default flags. Default (non-verbose) install-line
form unchanged.

### Fixed

- `--verbose-logging` install-line was wrapped in `/bin/sh -c '...'`,
  but `modprobe` already invokes commands via `system() → sh -c`. That
  created a second shell layer, so `$PPID` inside the inner shell
  pointed at the wrapper sh instead of `modprobe`. Result: `pcomm=sh`
  and `pexe=` showed the install-line content itself as the cmdline
  of the wrapper sh - not the actual caller. Fixed: drop the
  `/bin/sh -c '...'` wrapper. modprobe's own `sh -c` is the only
  shell layer; `$PPID` resolves directly to `modprobe`.
- `--verbose-logging` install-line used `$(cat /proc/$PPID/cmdline)`
  to read the cmdline. Shell command substitution strips NUL bytes
  from captured output, so `modprobe\0cpuid\0` became
  `modprobecpuid` in the logger message - argv elements concatenated
  with no visible separator. Fixed: pipe cmdline through `tr` to
  convert NULs to spaces (`tr '\0' ' '`) instead of relying on shell
  substitution.

### Added

- Log-injection hardening (defense-in-depth) in the `--verbose-logging`
  install-line. The cmdline is now also piped through
  `tr -d '\001-\010\013-\037\177'` to strip control bytes (newline,
  carriage return, form-feed, terminal-escape, DEL) before the logger
  message is built. Shell command substitution treats the substituted
  text as data (no second-pass expansion), so **command injection
  via attacker-controlled cmdline content is not possible** - this
  hardening covers log injection only (attacker fabricating fake log
  entries via embedded newlines, or terminal-control sequences
  appearing when an admin views the log with `cat`).
- New `MODULEJAIL_TR_PATH` environment variable (test-only plumbing,
  parallel to `MODULEJAIL_LOGGER_PATH`). `--verbose-logging` now
  requires `tr` to be executable; modulejail exits `EX_NOINPUT=66`
  with a clear message if `/usr/bin/tr` (or the override path) is
  absent, rather than silently generating broken install-lines that
  would emit `tr: command not found` into syslog at modprobe-time.
- New acceptance case `verbose-logging-requires-tr.sh` covering the
  missing-tr error path. Suite is now 34/34 PASS.

### Credit

@retry-the-user in
[issue #18](https://github.com/jnuyens/modulejail/issues/18) for the
real-time bug-hunting: both root causes were diagnosed correctly in
the issue thread (double-shell layering, NUL-stripping by shell
substitution) before this hotfix was committed. The command-injection
question that prompted the log-injection hardening also came from the
same thread.

### Notes

- Operators on v1.3.4 should upgrade to get the corrected
  `--verbose-logging` output. v1.3.4 operators not using
  `--verbose-logging` see no behavior difference between v1.3.4 and
  v1.3.5 (the default install-line is byte-identical).

## [1.3.4] - 2026-05-30

Patch release. One new flag (`--verbose-logging`), five new
`BASELINE_DESKTOP` entries (CPU power management + TUN/TAP), one
documented baseline-addition policy. v1.1.4 byte-identical install-
line body preserved under default flags (no change to default
behavior).

### Added

- `--verbose-logging` flag. Enriches the per-blocked-load `logger`
  call with the caller context, read from `/proc/$PPID/...`: the
  parent PID (`ppid`), audit `loginuid` (persists across `su`/
  `sudo`), parent short command name (`pcomm`), and `argv[0]`
  (`pexe`, naturally NUL-truncated; full `cmdline` is one
  `ps -fp <ppid>` away). Default `logger` output remains the bare
  `"blocked: <module>"` form. Requires `/usr/bin/logger` to be
  executable (modulejail exits `EX_NOINPUT=66` otherwise);
  mutually exclusive with `--no-syslog-logging`. Resolves the
  triage request from @retry-the-user in
  [issue #18](https://github.com/jnuyens/modulejail/issues/18).
  Three new acceptance cases cover the enriched install-line body,
  the mutex with `--no-syslog-logging`, and the
  logger-binary-missing error path.
- `BASELINE_DESKTOP` additions (5 modules, target audience is
  laptops / workstations where modulejail may run before all
  udev/late-load events have settled):
  - `intel_pstate`, `intel_cstate` - modern Intel CPU power
    management.
  - `amd_pstate` - AMD analog of `intel_pstate` (in-kernel since
    6.0).
  - `tun`, `tap` - VPN clients (WireGuard, OpenVPN), VirtualBox/
    VMware, qemu/KVM bridges.

### Changed

- Documented **baseline-addition policy** in the `modulejail`
  script (new comment block above the `Deliberately NOT in any
  baseline` section) and in `README.md` `## Contributing` (new
  `### Baseline-addition policy` subsection). Policy text:

  > Modules join a baseline only when there is observed operator
  > pain in that profile's target audience. CONSERVATIVE target =
  > bare-metal/VM Linux servers (hands-on admins, post-steady-state
  > runs). DESKTOP target = laptops/workstations (set-and-forget
  > UX, ModuleJail may run at any time including before all udev/
  > late-load events have settled). "Defensive add because the
  > kernel sometimes loads it late" is insufficient justification -
  > a real operator-reported breakage in the relevant profile's
  > target audience is the bar.

  `acpi_cpufreq` in `BASELINE_CONSERVATIVE` (added v1.3.2 with the
  same speculative reasoning the policy now disallows) is retained
  for backward compatibility; no future additions follow that
  pattern.
- `BASELINE_DESKTOP` comment header updated to reflect the new
  entries and the target-audience phrasing.

### Credit

- @retry-the-user in
  [issue #18](https://github.com/jnuyens/modulejail/issues/18) for
  the `--verbose-logging` motivation (triage of who-tried-to-load
  what for whitelist decisions).
- @teou1 in
  [issue #16](https://github.com/jnuyens/modulejail/issues/16) for
  the CPU power management + TUN/TAP suggestions and for the
  push-back that catalysed the baseline-addition policy.

### Notes

- `ntfs` declined from the same #16 feedback round. The
  `CONFIG_NTFS_FS` kernel option is explicitly marked backward-
  compat only in the current 7.x tree (`"NTFS filesystem is now
  handled by the NTFS3 driver"`); the actually-maintained driver
  remains `ntfs3` which is already in DESKTOP. Adding `ntfs` would
  pull in deprecated code paths that only exist for users who
  haven't migrated.
- Adding `intel_pstate` / `intel_cstate` / `amd_pstate` to
  `BASELINE_CONSERVATIVE` was considered and declined: on servers
  the cpufreq driver path is either kernel-built-in (the default
  on Debian / Ubuntu Server / RHEL / Amazon Linux), or loaded via
  udev modalias matching within milliseconds of boot. There is no
  load-on-user-action path for CPU governors on servers, so the
  policy bar for `CONSERVATIVE` addition is not met.

## [1.3.3] - 2026-05-29

Hotfix release. The v1.3.2 baseline additions (this morning) broke
the v1.1.4 byte-identical regression test in CI: three of the newly-
baselined modules (`inet_diag`, `tcp_diag`, `udp_diag`) were present
in the v1.1.4-era reference fixture, so moving them from blacklisted
to kept shifted the install-line count by 3 (6363 -> 6360). The
modulejail binary's behavior was correct in v1.3.2; the failing test
was a reference-fixture issue, not a code issue.

### Fixed

- `tests/fixtures/v1.1.4-regression/expected-blacklist.conf`
  regenerated to reflect the v1.3.2 baseline additions. The contract
  scope is clarified in `tests/cases/v1.1.4-regression.sh`: the
  v1.1.4 byte-identical regression contract applies to the install-
  line **rendering** (the per-line `install <name> /bin/true` form),
  not to the **set** of modules that end up in the file. Intentional
  baseline additions are allowed to change the module set; the test
  reference is updated in the same commit. Future baseline additions
  follow the same pattern.

### Notes

- Operators already on v1.3.2 do not need to upgrade for any
  behavioral reason; v1.3.3 ships identical modulejail logic. The
  upgrade is recommended only for clean CI signaling and to be on
  the latest tag.
- Adding `tests/run-fixtures.sh` to the pre-release pre-flight (it
  was previously implicit via CI-on-push; running it locally before
  tagging would have caught this).

## [1.3.2] - 2026-05-29

Patch release. Baseline maturation driven by operator feedback - the
DESKTOP and CONSERVATIVE profiles gain modules that turned out to be
load-on-demand in the wild but were not yet baseline-protected. No
flag changes; no behavior changes outside the keep-set growth. v1.1.4
byte-identical install-line body preserved (6363 / 6363 install lines).

### Added

- `BASELINE_CONSERVATIVE` now includes:
  - `inet_diag`, `tcp_diag`, `udp_diag` - inet socket diagnostics
    auto-loaded by `ss(8)`, `iotop(8)`, and most system-monitor tools
    (KDE System Monitor, GNOME System Monitor, btop, glances).
  - `acpi_cpufreq` - ACPI-based x86 CPU frequency governor. Loaded on
    most laptops and servers that don't use `intel_pstate`. Often
    built-in to distro kernels; baseline addition is a no-op there and
    safety-net on kernels where it ships as a module.
  - `tls` - kernel TLS (kTLS). Increasingly load-on-demand for
    HTTPS-heavy daemons and modern package managers. Server-side too
    (kTLS in nginx, NFS-over-TLS).
- `BASELINE_DESKTOP` (on top of the CONSERVATIVE additions above) now
  includes:
  - `f2fs` - modern flash-friendly filesystem, common on partition
    tools and external drives.
  - `ntfs3` - read/write NTFS driver, in-tree since 5.15. Standard
    for mounting Windows drives.
  - `isofs`, `cdrom` - ISO 9660 and optical-media support, for `.iso`
    mounting and CD/DVD drives.
  - `amd64_edac`, `i7core_edac`, `ie31200_edac` - CPU EDAC (memory
    error detection) for AMD and common Intel families. These are
    loaded by udev later in the boot sequence; including them in the
    baseline avoids the race where a ModuleJail run at steady-state
    might find them not-yet-loaded.

### Credit

@Dizirgee in [issue #16](https://github.com/jnuyens/modulejail/issues/16)
for the well-organized, evidence-based survey of modules that turned
out to need baseline protection. The feedback loop was nicely closed
by @teou1's `examples/blocked-module-popup.sh` (v1.3.1) which
@Dizirgee was using to catch the blocked-module attempts in real time.

### Notes

- Declined from the same issue as better-as-operator-`WHITELIST` rather
  than baseline-default: `ntfs` (superseded by `ntfs3`), `nbd`
  (sysadmin tool, not desktop default), `ib_core` (HPC/datacenter, not
  desktop). Operators with specific needs can add these to the
  `WHITELIST=` line near the top of the script.
- Manjaro forum operators have started a community knowledge base at
  https://forum.manjaro.org/t/howto-modulejail/187877 (authored by
  @andreas85) covering operator-specific module sets we don't bake
  into baselines.

## [1.3.1] - 2026-05-27

Documentation-heavy patch release. One small additive baseline change
(exfat in DESKTOP), one new operator-recipe example, two external doc
contributions, and a substantial new threat-model + defense-in-depth
documentation surface. No flag changes; no behavior changes outside
the DESKTOP profile keep-set. v1.1.4 byte-identical install-line body
still preserved (6363 / 6363 install lines).

### Added

- `exfat` in `BASELINE_DESKTOP`. Windows-formatted flash drives and SD
  cards above 32 GB default to exFAT; without this addition, plugging
  a Windows-formatted USB drive into a desktop-profile host after a
  ModuleJail run could fail to mount. Additive only; no module is
  blacklisted that wasn't already. Contributed by @tjmnmk in
  [PR #13](https://github.com/jnuyens/modulejail/pull/13).
- `examples/blocked-module-popup.sh`: a small desktop-session script
  that tails `journalctl -t modulejail` and fires `notify-send` for
  each blocked module load. Ships under `examples/` because it is a
  separate operator-launched recipe, not a ModuleJail feature (a
  longer-running popup tail would cross the v1 "no daemons" line; the
  v2.0-alpha "Managed Mode" roadmap covers the eventual built-in
  version). Contributed by @teou1 in
  [issue #12](https://github.com/jnuyens/modulejail/issues/12).
- New top-level `## Threat model` section in `README.md` making the
  scope explicit: ModuleJail defends against unprivileged-user → root
  privilege escalation via vulnerable kernel modules, and does **not**
  defend against attackers who already have root (root can `insmod`
  directly, bypassing `modprobe.d/` entirely). Cites the May 2026
  "Copy Fail" CVE (CVE-2026-31431, `algif_aead`) as the canonical
  threat-model fit.
- New `docs/DEFENSE-IN-DEPTH.md` with a 7-tier taxonomy of which
  kernel modules unprivileged users can autoload (socket families,
  AF_ALG crypto, FUSE setuid mount helpers, binfmt, char-devices,
  netlink, user-namespace amplifier) and 5 stand-alone hardening
  recipes that compose with ModuleJail (`kernel.modules_disabled=1`,
  disable unprivileged user namespaces, Secure Boot + lockdown mode,
  module signature enforcement, seccomp per service). Each recipe
  lists who it protects against, how to apply, and what breaks.
- New `## Failing on blocked module loads` section in `README.md`
  plus a full `-f` / `--fail-on-module-load` entry in the manpage
  SYNOPSIS and OPTIONS. The v1.2.3 `-f` flag existed but was
  undocumented. Contributed by @tjmnmk in
  [PR #14](https://github.com/jnuyens/modulejail/pull/14).
- New `## Options reference` table in `README.md` covering every
  flag plus the three `MODULEJAIL_*` environment variables.
  Contributed by @tjmnmk in
  [PR #14](https://github.com/jnuyens/modulejail/pull/14).

### Changed

- In-script `usage()` text extended to document the v1.3.0 flags that
  were added on the manpage side but missed in `--help`:
  `--dry-run`, `--quiet`, `--verbose`, `--output-format {json|logfmt}`,
  and the `-p none` profile arm. `modulejail --help`, the `README.md`
  options table, and the manpage are now in parity.
- README `## Scope of the blacklist (what it blocks, what it doesn't)`
  section now cross-references the new top-level `## Threat model` +
  `docs/DEFENSE-IN-DEPTH.md` instead of duplicating the framing inline.
- Manpage `HEADER FIELDS` section: minor prose cleanup of the
  `# kernel:` line description; behavior unchanged.
- README native-package install snippets: stale `1.2.4` filename
  references in the `dpkg -i` / `rpm -i` lines (left over from the
  v1.3.0 release URL bump) are now consistent with the download URL.

### Internal

- AUR `modulejail` PKGBUILD switched to sequoia-sqv signature
  verification. New `prepare()` invokes `sqv` against a pinned
  `modulejail-signing-key.gpg` shipped in the AUR repo; local source
  filenames use non-trigger extensions (`.tarball-signature`, `.gpg`)
  so `makepkg`'s built-in gpg verifier does not compete. Published as
  AUR `modulejail 1.3.0-2` on 2026-05-25 ahead of this release (no
  upstream code change in that pkgrel). The v1.3.0 GitHub release now
  carries `v1.3.0.tar.gz.sig` as a third asset alongside the .deb and
  .rpm. Per AUR comment from @Velocifyer (2026-05-24): "use sqv, not
  gpg."

### Credit

- @teou1 for [issue #12](https://github.com/jnuyens/modulejail/issues/12)
  (the popup-script contribution and a wiki HOWTO on the Manjaro
  forum at https://forum.manjaro.org/t/howto-modulejail/187877,
  authored by @andreas85).
- @tjmnmk (Adam Bambuch) for PRs #13 and #14, and for picking up
  co-maintainership coordination on AUR `modulejail-git`.
- @Velocifyer for the AUR comment that drove the sequoia-sqv switch.

## [1.3.0] - 2026-05-24

Operator-flexibility CLI surface (four new flags, one new profile, one
new header line) and the first release cut from a hardened pipeline
(GPG-signed annotated tags going forward, GitHub Actions CI matrix on
every push / PR / tag). Single biggest release since v1.2.0.

### Added

- New `-p none` profile. Produces a blacklist that preserves only the
  currently-loaded module set (`lsmod`) and the `--whitelist-file`
  entries, with NO built-in baseline added. Most aggressive profile;
  recommended only when `--whitelist-file PATH` is supplied. The >99%
  blacklist sanity guard is skipped on this profile and an `info:` line
  documents the skip on stderr. Supports the centrally-generated
  deny-list / shared-node operator pattern from frymaster on
  r/archlinux. Closes OPT-01.
- New `--dry-run` flag. Runs the full pipeline (compute the blacklist
  set, render the header, fingerprint the body) but writes NOTHING
  under `/etc/modprobe.d/`. The would-be header is rerouted to stderr;
  `DRY-RUN: would blacklist N modules` summary on stdout. Exit code 0
  on simulated success. Combines cleanly with every other flag. Closes
  OPT-02.
- New `--quiet` flag suppresses all non-error stderr output (info /
  notice lines and the post-run human summary). `error:` lines still
  fire so fleet automation case-splitting on sysexits codes remains
  correct. Closes OPT-03 (quiet half).
- New `--verbose` flag emits per-module decision lines on stderr,
  produced by a single-pass `awk` (O(n), one fork). Mutually exclusive
  with `--quiet` (combining exits `64 EX_USAGE`). Closes OPT-03
  (verbose half).
- New `--output-format json` / `--output-format logfmt` flags emit a
  machine-readable run summary to stdout on success. Schema v1: 11
  fields including `tool_name`, `tool_version`, `kernel_version`,
  `profile`, `modules_available`, `modules_loaded`,
  `modules_blacklisted`, `fingerprint` (sha256, raw hex),
  `output_path`, `dry_run` (bool), `whitelist_file`. JSON form
  round-trips through `jq`; logfmt form round-trips through standard
  logfmt parsers. `--output-format` bypasses `--quiet` (the
  machine-readable summary survives the silencer) but never emits on
  error. Closes OPT-04.
- New `# kernel version: <uname -r>` line in the generated blacklist
  header, on a separate line from the existing ModuleJail version and
  sha256 fingerprint annotations. Lets a recipient of a
  centrally-deployed deny-list see which kernel's module tree produced
  it. The v1.1.4 byte-identical install-line body is preserved under
  `--no-syslog-logging` (6363 / 6363 install lines). Closes HDR-01.
- Twelve new acceptance cases under `tests/cases/` locking the Phase 5
  surface (`-p none`, `--dry-run`, `--quiet`, `--verbose`,
  `--output-format json|logfmt`, `HDR-01` header lock, and the
  `--quiet` + `--verbose` mutex). Total host-local acceptance suite is
  now 30 cases.
- New `## Verifying releases` section in `README.md` documenting the
  `git tag -v v1.3.0` verification path, expected `gpg: Good signature`
  output, two key-import paths (`curl https://github.com/jnuyens.gpg |
  gpg --import` and `gpg --recv-keys <FPR>`), and a maintainer-aside
  `> [!TIP]` callout for the one-time `git config tag.gpgsign true`
  setup.

### Changed

- Generated blacklist header gains a new `# kernel version:` line per
  HDR-01 above. The install-line body remains byte-identical to v1.1.4
  under `--no-syslog-logging` per the D-39 contract; only the header
  annotation set grows.

### Security

- **Annotated release tags are now GPG-signed.** `v1.3.0` is the first
  signed tag; `v1.0.0..v1.2.4` are intentionally left as
  annotated-but-unsigned (history not rewritten; downstream packagers
  rely on commit-immutability). Verification path documented in
  `README.md` `## Verifying releases`. Signing-key fingerprint
  published in the release notes. Closes REL-04.

### Internal

- New `.github/workflows/ci.yml` runs `tests/run-fixtures.sh` on every
  push to `master`, every PR, and every tag push. Five explicit named
  jobs: `lint` (shellcheck across `modulejail`,
  `tests/run-fixtures.sh`, `tests/lib/*.sh`, `tests/cases/*.sh`,
  `scripts/*.sh`) plus `arch` + `alpine` + `opensuse` (the three
  already-supported fixture-tier distros) plus `host-local`. Each
  fixture job calls the same harness the local fixture-test path uses
  (no parallel test logic). Branch protection on `master` requires all
  five checks. Zero secrets in the workflow; only first-party
  `actions/checkout@v4` is used. Closes REL-05.
- `tests/run-fixtures.sh` gains `--only-container DISTRO` and
  `--only-host-local` per-axis selector flags. Three-way mutex with
  `--filter PATTERN`; `DISTRO` is allowlisted against
  `{arch, alpine, opensuse}`; bad usage exits `64 EX_USAGE`. Used by
  the CI matrix to dispatch one job per axis.
- `tests/lib/case-env.sh` split into a slim `case-env.sh` (shared
  boilerplate, centralized `EXIT / INT / HUP / TERM` trap) plus new
  `tests/lib/case-tree.sh` (synthetic kernel-module-tree builder,
  13 representative touches, 50-dummy padding, fake `/proc/modules`).
  `tests/cases/v1.1.4-regression.sh` now sources `case-env.sh` only
  (drops the duplicated boilerplate, migrates four failure paths to
  `case_fail`); the v1.1.4 6363 / 6363 byte-identical install-line
  body contract still holds. Twenty-seven other host-local cases
  source `case-tree.sh` for the synthetic tree builder; two
  open-coded outliers (`emit-install-line-sanitize.sh`,
  `ssh-unreachable-regression.sh`) are deliberately untouched.
  Closes IN-03.
- `man/modulejail.8.in` line 7 `.TH` date is now a `__DATE__`
  placeholder substituted by `packaging/build.sh` at build time
  (parallel to the existing `__VERSION__` substitution). Honours
  `SOURCE_DATE_EPOCH` per reproducible-builds.org, with GNU/BSD
  `date` fallback (`date -u -d '@SDE'` first, `date -u -r SDE`
  second) so both Debian/Fedora build hosts and the macOS dev host
  produce the same output. Closes IN-04.

### Notes

- The v1.1.4 byte-identical install-line body contract (D-39) is held
  through every Phase 5 and Phase 6 commit; `--no-syslog-logging`
  still produces the exact v1.1.4 bytes (6363 / 6363 install lines).
- Phase 6 introduces signed tags forward only. Earlier releases
  (v1.0.0 through v1.2.4) remain annotated-but-unsigned by design;
  re-signing them would require force-pushing history and break
  downstream packagers' commit-immutability assumptions.

## [1.2.4] - 2026-05-20

### Added

- An invocation header: can be copied and pasted for reproducible results.

## [1.2.3] - 2026-05-19

### Added

- New `-f` / `--fail-on-module-load` flag. When set, blocked module
  loads return a non-zero exit code (`modprobe` fails loudly) instead
  of silently succeeding with `/bin/true` / `exit 0`. Useful for
  operators running CI or Ansible against `modprobe` who want
  blacklisted-module attempts to surface as failures rather than
  silent skips. Default behavior unchanged.
- New install-line forms for the flag-on case:
    - silent form: `install <name> /bin/false`
    - logger form: `install <name> /bin/sh -c '/usr/bin/logger -t modulejail "blocked: <name>" 2>/dev/null; /bin/false'`
- Two new acceptance cases:
    - `tests/cases/fail-on-module-load-silent.sh`
    - `tests/cases/fail-on-module-load-logger.sh`

### Compatibility

- The default-off install-line bytes are byte-identical to v1.2.2 in
  both the silent and logger paths. The v1.1.4 byte-identical
  regression contract (`tests/cases/v1.1.4-regression.sh`) still
  passes (6363 / 6363 install lines).
- New header annotations when the flag is set:
    - `# install-line: /bin/false (silent, --fail-on-module-load)`
    - `# install-line: /bin/sh + logger + /bin/false (syslog tag: modulejail, --fail-on-module-load)`
  Default-off header strings unchanged.

### Credit

Proposed by @tjmnmk in [PR #4](https://github.com/jnuyens/modulejail/pull/4); applied directly with the following adjustments to fit the project's POSIX and byte-identical contracts:

- `local install_final_cmd` (a bash/ksh extension; not POSIX) replaced with explicit branching in `emit_install_line`.
- The default-off (`FAIL_ON_MODULE_LOAD=0`) logger path now preserves the trailing `; exit 0` byte-for-byte, instead of swapping to `; /bin/true`. The byte-identical contract for default behavior is intact.
- Two new acceptance cases added under `tests/cases/`.

## [1.2.2] - 2026-05-18

One-line follow-up to v1.2.1: when the host has neither `curl` nor
`wget`, the best-effort update check now leaves an operator-visible
breadcrumb instead of silently giving up.

### Added

- `check_for_updates` emits `modulejail: notice: no curl/wget in PATH,
  cannot check for update` to stderr when neither downloader is
  available on `$PATH`, then returns 0 (the function's documented
  always-succeed contract is preserved). Severity-prefix matches the
  other three `notice:` lines in the same function ("newer release
  available" etc.). Authored by @pepa65 in [PR #1].

### Notes

- `check_for_updates` is best-effort (documented at the function's
  block-comment header). Its exit code is independent of blacklist
  generation; this release does not change any exit-code semantics for
  the script's main job.
- v1.1.4 byte-identical regression: 6363/6363 install lines preserved
  (this patch does not touch the blacklist-rendering codepath).
- Packaging metadata (`packaging/{deb,rpm}/`) and `man/modulejail.8.in`
  pick up `1.2.2` via the existing `__VERSION__` substitution in
  `packaging/build.sh`; the `.TH` line in the manpage stays at
  `2026-05-18` (same calendar day as 1.2.0 / 1.2.1).

[PR #1]: https://github.com/jnuyens/modulejail/pull/1

## [1.2.1] - 2026-05-18

Bundled cleanup pass discharging four code-review findings, two
cosmetic items, and three carry-forward items from the v1.0.0 audit.
No new features, no UX changes.

### Fixed

- `parse_whitelist_file` now propagates real `awk` failures to a
  typed sysexits exit code under `set -eu`. Previously the
  `_awk_status=$?; if [ ... ne 0 ]; then exit $EX_DATAERR; fi` tail
  was dead code: `set -eu` aborts the shell at the `awk` line on any
  non-zero awk exit, before the `if` can run. The new shape brackets
  the `awk` call with `set +e` / `set -e`, captures `rc=$?`, and
  routes 65 to `EX_DATAERR` (the documented data-error path) and any
  other non-zero exit to `EX_OSERR` (awk-internal failure: OOM,
  signal, future program-edit syntax error). Fleet automation
  case-splitting on sysexits codes now reads correctly.
- `tests/run-ssh-hosts.sh` now classifies unreachable hosts as
  `UNREACHED` (harness exit 2) instead of mis-counting them as
  `OVERALL_FAIL` (exit 1). The pre-fix shape
  `if ! run_host ...; then rc=$?` captured the inverted-condition
  `!` exit (always 0 inside the `then` branch under POSIX `/bin/sh`,
  dash, and bash), so the rc=2 dispatch was dead. Replaced with
  `set +e; run_host ...; rc=$?; set -e; case "$rc" in ...`. The
  documented exit-code contract on lines 33-37 is now actually
  enforced.
- Header-annotation byte string aligned to comma form (was a
  semicolon in the implementation): `# install-line:
  /bin/true (silent, --no-syslog-logging or logger absent)`. Edited
  in modulejail, the manpage, the README, and the two logger test
  cases that asserted the byte string.
- Whitelist-file lines may now carry leading whitespace. The `awk`
  validator strips leading whitespace symmetric with the existing
  trailing-whitespace strip before the canonical-regex check, so an
  indented module name (e.g. `  vfio_pci` copy-pasted from a YAML or
  other indented source) is accepted rather than rejected as
  `EX_DATAERR`.
- README.md audited against the two v1.0.0 carry-forward items; both
  are already-discharged. The dependency list at line 122-123 already
  names `awk, comm, find, sha256sum, and standard coreutils`
  correctly (the script truly invokes none of `grep`, `sed`); the
  stale "420 lines" claim was already removed from the README in an
  earlier edit (the script has grown well past that, and any pinned
  count would invite future rot). No further edits needed.

### Security

- Defense-in-depth: `list_universe` and `list_loaded` now filter
  their output to the canonical kernel-module regex
  `^[a-zA-Z0-9_]+$` before names can reach `emit_install_line`.
  Severity: medium; not user-reachable today without root-equivalent
  write access to `/lib/modules/$(uname -r)/`. Closes the documented
  "strict regex is the gate" contract for both the `--whitelist-file`
  path (already gated by `parse_whitelist_file`) AND the filesystem-
  walk path (previously un-gated). Pre-fix reproduction: a `.ko*`
  file under `/lib/modules/$KVER/` with a single quote in its
  basename flowed unescaped into the generated install line, breaking
  the shell-quoting of the logger form (`install evil'name /bin/sh
  -c '/usr/bin/logger ...'`) and causing `modprobe` to evaluate
  syntactically malformed shell at module-load time. New regression
  test `tests/cases/emit-install-line-sanitize.sh` feeds three
  adversarial characters (single quote, `$IFS`, whitespace) through
  the full pipeline under both install-line forms and asserts the
  generated file contains none of those characters in any
  install-line module-name token.

### Changed

- `tests/run-fixtures.sh` with no flags now ALWAYS runs every
  host-local case under `tests/cases/*.sh` (15 cases as of v1.2.1).
  The container distro matrix (arch, alpine, opensuse) is additive
  when a docker or podman runtime is available. Pre-fix, the
  no-container-runtime path exited 77 without running anything, so
  the host-local cases under `tests/cases/` (whitelist-file-*,
  logger-*, v1.1.4-regression) were silently skipped on every
  developer-laptop invocation.

### Added

- `tests/cases/ssh-unreachable-regression.sh`: regression guard for
  the SSH-host harness exit-code routing fix. Drives the harness
  against a guaranteed-unreachable host
  (`unreachable-modulejail-test-host.invalid`, RFC 2606 reserved
  TLD), asserts harness exit 2 and `UNREACHABLE` SUMMARY token.
  Hermetic: no real SSH server, no `~/.ssh/config` dependency, no
  sudo; total wall-clock <100ms on the dev box.
- `tests/cases/emit-install-line-sanitize.sh`: regression guard for
  the defense-in-depth filter. Builds a synthetic
  `/lib/modules/$KVER/kernel/` tree with three adversarial `.ko`
  basenames, runs `modulejail` under both install-line forms,
  asserts the generated blacklist contains no adversarial characters
  in any install-line module-name token. Mutation-tested against a
  pre-fix `modulejail` (filter absent): correctly FAILs with
  diagnostic dumps showing the leaked install lines.

### Deferred (with rationale)

- `case-env.sh` duplication in `v1.1.4-regression.sh`:
  v1.1.4-regression's open-coded REPO_ROOT/CASE_TMP/trap boilerplate
  is kept. Refactoring `case-env.sh` to support a
  `CASE_ENV_NO_UNIVERSE` opt-out would touch the contract used by
  all 13 other host-local cases, for the marginal benefit of ~20
  fewer duplicated lines in the one case whose synthetic-tree needs
  are wildly different (6474 sharded files vs. ~63 hand-listed). The
  v1.1.4-regression case is the safety contract for the release;
  isolating its open-coded boilerplate is the lower-risk choice.
- Hardcoded dates in manpage and rpm spec: `__DATE__` substitution
  not plumbed. The rpm spec changelog inherently needs a manual
  per-release edit (new top changelog block; prior entries must NOT
  change), so `__DATE__` saves nothing there. The manpage `.TH` line
  could use `__DATE__` cleanly but it saves no release-checklist
  step (the human still has to bump VERSION and write CHANGELOG.md).
  Recorded as a release-checklist item: on every release bump
  `man/modulejail.8.in:7` `.TH` date and add a new
  `packaging/rpm/modulejail.spec.in` changelog block.

## [1.2.0] - 2026-05-18

### Added

- New `--whitelist-file PATH` flag (closes [#2](https://github.com/jnuyens/modulejail/issues/2)).
  Reads a site-local whitelist file (one module name per line, `#` comments,
  blank lines ignored), validates each line against `[a-zA-Z0-9_-]+`, refuses
  group- or world-writable files, and appends valid names to the in-script
  `WHITELIST`. Operators no longer lose site-local additions on
  `.deb` / `.rpm` / `curl | sh` reinstalls.
- **Default path** `/etc/modulejail/whitelist.conf`. When the flag is not
  passed and this file exists, ModuleJail auto-detects it with the same
  strict mode and content gates and prints an `info:` line on stderr so
  the choice is never silent. Addresses the silent-error-on-forgotten-flag
  concern raised by @bpmartin20 and @james-rimu in
  [#2](https://github.com/jnuyens/modulejail/issues/2).
- New `--no-whitelist-file` flag to skip the default file for a single run.
  Mutually exclusive with `--whitelist-file PATH` (combining exits
  `64 EX_USAGE` with a clear error).
- New `--no-syslog-logging` flag. Forces the v1.1.4-style
  `install <name> /bin/true` install-line body, for operators who require
  byte-identical output across versions or run on hosts without
  `/usr/bin/logger`.
- New `MODULEJAIL_LOGGER_PATH` env-var override (test-only plumbing, parallel
  to `MODULEJAIL_PROC_MODULES` / `MODULEJAIL_KVER` / `MODULEJAIL_MODULES_ROOT`).
- New `MODULEJAIL_MODULES_ROOT` env-var override (test-only plumbing): lets
  host-local test cases on non-Linux dev boxes exercise the full pipeline
  against a synthetic `/lib/modules` tree.
- New `MODULEJAIL_DEFAULT_WHITELIST_FILE` env-var override (test-only plumbing)
  for the default-path auto-detection.
- New header annotation `# install-line: ...` documents which install-line
  form is in the generated file.
- New regression fixture under `tests/fixtures/v1.1.4-regression/` pinning
  v1.1.4 output as a permanent baseline (`tests/cases/v1.1.4-regression.sh`).
- Twelve new acceptance cases under `tests/cases/`: nine for `--whitelist-file`
  (happy path, missing file, bad permissions, malformed module name,
  comments-and-blanks, default-path used, default-path opt-out via
  `--no-whitelist-file`, dash-form normalisation regression,
  `--whitelist-file PATH` + `--no-whitelist-file` mutual exclusion),
  three for the logger install-line forms (default-on, opt-out, absent-fallback).

### Fixed

- Whitelist-file entries written in dash form (`nft-compat`) are now
  normalised to underscore form before joining the keep-set, matching the
  documented behaviour and the normalisation already applied by
  `list_baseline` / `list_whitelist` / `list_universe`. Before this fix,
  dash-form entries silently failed to match `/proc/modules`'s underscore
  form and the module was blacklisted anyway. Caught in code review
  before release.

### Changed

- **Default behaviour change:** when `/usr/bin/logger` is executable on the
  host running modulejail (and `--no-syslog-logging` is not set), generated
  install lines now call `logger -t modulejail "blocked: <name>"` so blocked
  module load attempts produce a syslog entry tagged `modulejail`. View via:
    - `journalctl -t modulejail --since '1 hour ago'` on systemd hosts
    - `grep modulejail /var/log/syslog` on syslog hosts

  Set `--no-syslog-logging` to restore the exact v1.1.4 install-line body.
  The generated file's header annotation (`# install-line: ...`) records
  which form was emitted.

### Security

- Whitelist file is rejected if its mode allows group-write or world-write
  (`mode & 022 != 0`), exiting `EX_NOPERM=77` with a `chmod go-w PATH` hint.
  Same hardening sshd applies to `authorized_keys` and sudo applies to
  `sudoers`. Each non-comment line is strictly validated against
  `[a-zA-Z0-9_-]+` to prevent command injection into the generated
  `modprobe.d` file. Rejection exits `EX_DATAERR=65` with a stderr message
  citing the file path, line number, and offending content.

### Internal

- New `EX_DATAERR=65` constant in the sysexits.h block (numeric order between
  `EX_USAGE=64` and `EX_NOINPUT=66`). Documented exit code in `--help`.
- POSIX-portable octal mode parsing (no bashism `$((8#$x))`); shellcheck
  `--shell=sh` clean.
- Pre-existing latent bug fixed: the `cleanup()` EXIT trap's
  `[ -n "$tmp" ] && rm -f "$tmp"` last command silently clobbered explicit
  `exit $EX_*` codes under dash/POSIX `/bin/sh` whenever `$tmp` was still
  empty. Rewritten as an `if`/`then` block with an explicit trailing
  `return 0`. Surfaced by the new whitelist-file rejection paths.
- `tests/run-fixtures.sh` gained `--filter PATTERN` mode for host-local case
  scripts under `tests/cases/`; the default no-flag mode (full distro fixture
  matrix) is unchanged.
- Header annotation does NOT enter the fingerprint computation (fingerprint
  is a function of canonical inputs (kernel, profile, loaded, baseline,
  whitelist), not render-time decisions). Two runs on identical inputs with
  different `--no-syslog-logging` states therefore produce different
  install-line bodies but the same `# fingerprint:` line, preserving the
  v1.0.0 fleet-correlation contract.

### Drivers

- GitHub [Issue #2](https://github.com/jnuyens/modulejail/issues/2)
  (bpmartin20): external whitelist persistence ask.
- Vincent Homans (email feedback, 2026-05-13): syslog visibility ask and
  modprobe-override-scope clarification ask.

## [1.1.4] - 2026-05-13

### Added

- Project logo on the README.

### Changed

- Container fixture is version-agnostic (no longer hardcoded to `1.0.0`
  strings) and gains four new assertions covering the v1.1.x update-check
  surface, including a static regression guard against the v1.1.2
  busybox-wget bug.

## [1.1.3] - 2026-05-13

### Fixed

- Update check now works on Alpine / busybox wget. The wget invocation used
  GNU long-form flags (`--quiet`, `--max-redirect=5`, `--output-document=-`)
  that busybox wget rejects, causing the check to silently exit non-zero on
  every Alpine host. Switched to the universal short-flag subset
  (`-q`, `-T 10`, `-O -`) and dropped `--max-redirect` (the GitHub tags API
  does not redirect).

## [1.1.2] - 2026-05-12

### Added

- `modulejail(8)` manpage, installed at `/usr/share/man/man8/modulejail.8.gz`.

## [1.1.1] - 2026-05-12

### Changed

- Swap the order of `Why?` and `What ModuleJail is` in the README so the
  motivation leads.
- Drop the per-distro `%dist` suffix from the RPM filename (was
  `modulejail-X.Y.Z-1.el9.noarch.rpm`, now `modulejail-X.Y.Z-1.noarch.rpm`).
  ModuleJail is a noarch shell script with no per-major-RHEL semantics.

## [1.1.0] - 2026-05-12

### Added

- `.deb` and `.rpm` packaging under `packaging/` with
  `packaging/build.sh` driver.
- Optional post-run check for a newer release on GitHub: silent on any
  failure mode, 10-second hard timeout, only complains when reachable and a
  newer tag exists. Honours `MODULEJAIL_NO_UPDATE_CHECK=<any non-empty>`
  to disable.

## [1.0.1] - 2026-05-12

### Changed

- Documentation cleanup release.

## [1.0.0] - 2026-05-12

### Added

- Initial release. Single POSIX shell script that snapshots
  `/proc/modules`, walks `/lib/modules/$(uname -r)`, computes the complement
  against a built-in baseline plus the sysadmin `WHITELIST`, and writes a
  `modprobe.d` blacklist file.
- Three baseline profiles (`minimal`, `conservative`, `desktop`).
- SemVer `VERSION` constant; sysexits.h-aligned exit codes
  (`64`, `66`, `70`, `71`, `73`, `77`).
- Deterministic SHA-256 fingerprint header: byte-identical idempotency on
  identical inputs.
- Cross-distro support (Debian/Ubuntu, RHEL/Rocky/Fedora, Arch, Alpine,
  openSUSE) with no per-distro code branches.
- Container fixture harness (`tests/run-fixtures.sh`) and SSH-host
  acceptance harness (`tests/run-ssh-hosts.sh`).
- GPL-3.0-only license.

[1.2.0]: https://github.com/jnuyens/modulejail/releases/tag/v1.2.0
[1.1.4]: https://github.com/jnuyens/modulejail/releases/tag/v1.1.4
[1.1.3]: https://github.com/jnuyens/modulejail/releases/tag/v1.1.3
[1.1.2]: https://github.com/jnuyens/modulejail/releases/tag/v1.1.2
[1.1.1]: https://github.com/jnuyens/modulejail/releases/tag/v1.1.1
[1.1.0]: https://github.com/jnuyens/modulejail/releases/tag/v1.1.0
[1.0.1]: https://github.com/jnuyens/modulejail/releases/tag/v1.0.1
[1.0.0]: https://github.com/jnuyens/modulejail/releases/tag/v1.0.0
