# `pyria.nix`, an experiment for secure declarative environments

*in memory of envoidia*

## what is pyria?

pyria is, in a way, a manifestation of my paranoia. in that same way, it is a
dream that there *is* a way for us to stay secure in today's terrifying world,
to mitigate the risk that comes from one half of the tech world evolving faster
than the backbone it leans on. 

pyria is an experiment, too. there's no proof this works in practice any better
than just lobbing a firewall and severe sanitization behind any connection, but
every line of configuration in this flake assures that this isn't some security
theatre either. 

pyria's nixos module currently focuses on kernel-space hardening, and apparmor
compatibility for nix. this is intentional. there are ideas in the basin for
securing the boot process, more userspace hardening, etc, but they are not 
close enough to completion to include in this project as it stands.

there is no home-manager module yet: the flake exports the two nixos modules
(`pyria`, `pyria-boot`) and `lib.exemptFromAllocator` (see the allocator
section on page 2), which works from home-manager as well. a home-manager
subset of the nixos module is planned.

despite that, do note that this project is still a work in progress. i run a
lot of the configurations set up on this flake on my own linux install, but i'm
still working out a lot of kinks in the armor of this machine. we've come a
long way with what we have, but there's a long way to go and a lot of code 
that's yet to be written. keep checking for updates, i'm sure more will come
soon.

## what's available now?

### nixos module: `pyria`

this is pyria's base module, this is what you want to use to build secure
systems and what most people will use the most. this serves as page 1 and 2 of
the hardening documentation found below.


# `pyria` hardening documentation

## page 1: hardening the kernel

the most obvious step in hardening a linux distro is to harden the kernel. we
offer configuration as to what flavor (version) and config (sysctls and
kernel parameters) are used. these config options are available at
`config.pyria.kernel.{flavor,config,userNamespaces}`

every knob below was checked against the nixos 7.3 kernel and nixpkgs 26.11.
knobs that only exist on other distros' kernels are silently ignored by the
kernel, which makes them worse than useless: they look like protection.

for the same reason `pyria.kernel` is x86_64 only for now and says so with an
assertion: `ia32_emulation`, `vsyscall`, `intel_iommu`, `mem_encrypt` and the
mmap entropy limits are x86 things, and another architecture would drop or
reject them without a word.

### kernel flavor

`flavor` is `"mainline"` (`linuxPackages_latest`, the default) or `"lts"`.
the `"hardened"` flavor (linux-hardened) is gone: nixpkgs removed
`linux_hardened` in 26.05 for lack of maintenance, and pyria's own build of it
never evaluated. an unmaintained fork is worse than a patched mainline, so its
protections are approximated with the params and sysctls below instead.
setting `flavor = "hardened"` fails with an assertion explaining this.

for context, nixos itself stopped shipping a hardening baseline: 26.05 removed
`profiles/hardened` ("more of a grab bag of settings than a cohesive security
policy") and 26.11 removed `security.unprivilegedUsernsClone`. pyria is
deliberately the opinionated baseline nixos no longer is.

### `"common"` kernel configuration

this is the secure daily-driver baseline (the default; `"hardened"` is still
accepted as its old name). it incorporates everything that was previously split
across the `"loose"` and `"hardened"` tiers — there is no longer a softer
option. user namespaces stay available here, because browsers, flatpak and
proton depend on them; see `userNamespaces` below.

####  kernel parameters

- `init_on_alloc/init_on_free=1` - zero out memory when its allocated or freed,
this mitigates use-after-free bugs wrt leaking old data
- `slab_nomerge` - the kernel normally merges "slab caches" with similar sizes
to save memory, merging creates possible exploitation paths. this disables that
feature.
- `slab_debug=ZP` - enables red zones and poisoning for the kernel slab
allocator, catching heap corruption at the cost of a small performance hit.
- `randomize_kstack_offset=on` - randomizes the kernel stack offset on every
syscall. this makes stack-based kernel exploits much harder to aim.
- `page_alloc.shuffle=1` - randomizes the free page list, making some classes
of heap attacks significantly harder.
- `pti=on` (via `security.forcePageTableIsolation`) - page table isolation, the
meltdown fix. keeps kernel page tables out of userspace, even on cpus that
claim not to need it.
- `spectre_v2=on` - spectre variant 2 mitigation.
- `spec_store_bypass_disable=on` - spectre v4 mitigation.
- `mds=full` - mitigates microarchitectural data sampling, preventing a class
of bugs that leak data across cpu boundaries.
- `kvm.nx_huge_pages=force` - forces NX bits on KVM huge pages, mitigating the
iTLB multihit vulnerability.
- `iommu=force`, `intel_iommu=on`, `iommu.strict=1`, `iommu.passthrough=0` -
enables the iommu in strict mode on both vendors, devices can only DMA to
memory they're explicitly allowed to access. prevents a compromised/malicious
device from reading arbitrary memory. (this used to be `amd_iommu=on`, which
isn't a value that parameter accepts; amd's iommu is on by default anyway.)
- `efi=disable_early_pci_dma` - disables pci dma prior to iommu initialization,
preventing early-boot malicious/compromised devices from reading arbitrary
memory.
- `mem_encrypt=on` - enables memory encryption. for my amd machine, this is SME;
my bios supports TSME so this is redundant but it's nice to explicitly opt-in.
ignored on intel.
- `random.trust_cpu=off` - we refuse to exclusively trust the cpu for entropy,
opting to include `jitterentropy_rng` as an initrd module to help.
- `random.trust_bootloader=off` - we also refuse to trust the bootloader for
entropy.
- `vsyscall=none` - removes the vulnerable legacy vsyscall mechanism.
- `debugfs=off` - explicitly disables debugfs, which exposes internal kernel
information.
- `module.sig_enforce` - block all unsigned modules. since 7.3 this needs the
module certs embedded in the kernel image, which `kernel/module-certs.nix`
does; without it nothing, including your disk driver, would load.
- `lockdown=confidentiality` - kernel lockdown mode; blocks `/dev/mem`, raw
disk access, hibernation, and other paths that could leak or overwrite kernel
memory. this is the highest lockdown level.
- `nohibernate` + `kernel.kexec_load_disabled=1` (via
`security.protectKernelImage`) - no replacing the running kernel.
- `oops=panic` - if the kernel hits an oops, panic instead of continuing. a
kernel that has oops'd is likely in a vulnerable state.
- `bdev_allow_write_mounted=0` - nothing but the mounted filesystem itself may
write to a mounted block device. closes a class of exploits that corrupt a
filesystem by writing to its raw device underneath it. cost: tools that write
to mounted devices (some partition editors, live `dd` onto a mounted disk)
refuse.
- `apparmor=1` and `lsm=...,apparmor,...` - set by the nixos apparmor module
when `pyria.security.apparmor` is on (pyria no longer adds `apparmor=1` by
hand). the `lsm=` part is what actually stacks apparmor next to landlock and
yama.

*removed:* `ima_appraise=enforce`, `ima_appraise_tcb`, `ima_hash=sha256`.
nixpkgs builds the kernel with IMA but without `CONFIG_IMA_APPRAISE`, so these
did nothing, and the nix store can't carry the `security.ima` xattrs appraisal
needs anyway. the nix-shaped way to get "only run verified code" is IPE (built
into nixpkgs kernels since 6.12) enforcing a dm-verity store; that's on the
list for page 3.

#### sysctl parameters

- `vm.mmap_rnd_bits=32` / `vm.mmap_rnd_compat_bits=16` - maximum ASLR entropy
for memory mappings.
- `vm.mmap_min_addr=65536` - prevents mapping the zero page, eliminating null
pointer dereference exploits.
- `kernel.kptr_restrict=2` - hides kernel pointers from all users incl root.
- `kernel.dmesg_restrict=1` - only root can read `dmesg`.
- `kernel.printk="3 3 3 3"` - limits what kernel messages get printed to the
console.
- core dumps are discarded via `systemd.coredump` (`Storage=none`,
`ProcessSizeMax=0`). this used to be `kernel.core_pattern="|/bin/false"`, but
nixos has no `/bin/false` and systemd-coredump owns that sysctl.
- `fs.suid_dumpable=0` - setuid programs dont produce core dumps to begin with.
- `net.core.bpf_jit_harden=2` - hardens the BPF JIT compiler, reducing its
attack surface.
- `kernel.unprivileged_bpf_disabled=1` - only root can load BPF programs.
- `vm.unprivileged_userfaultfd=0` - restricts the `userfaultfd` syscall to
root, mitigating some heap exploit techniques.
- `fs.protected_hardlinks/symlinks=1` - prevents hard/symlink-based TOCTOU
attacks.
- `fs.protected_regular/fifos=2` - extends the above protection to regular/fifo
files, and prevents privilege escalation via O_CREAT.
- `dev.tty.ldisc_autoload=0` - disables automatic TTY line discipline module
loading.
- `kernel.sysrq=4` - a bitmask, not a level: 4 leaves only keyboard control
(SAK, which kills everything on the current console, and unraw). sync (16),
remount (32), signalling (64), reboot (128) and the debugging dumps (8) are all
off.
- `kernel.warn_limit=100` / `kernel.oops_limit=100` - panic after 100 kernel
WARN()s or oopses. `oops=panic` already panics on the first oops in most
contexts; these catch exploits that brute-force through repeated warnings or
oopses that don't panic. a healthy machine never gets near 100.
- `kernel.randomize_va_space=2` - full ASLR.
- `kernel.perf_event_paranoid=2` - the strictest level mainline implements:
unprivileged users can profile their own userspace and nothing else. the `3`
many guides set (no perf at all without `CAP_PERFMON`) is a debian/grsecurity
patch and behaves exactly like 2 on a nixpkgs kernel, so pyria doesn't pretend.
kernel-side perf is also closed by `lockdown=confidentiality`.
- `vm.swappiness=1` - keep anonymous memory (keys, decrypted data) out of
disk-backed swap as long as possible. with `zramSwap` on it's 180 instead:
there swap never leaves ram, and the kernel should use it early.
- `kernel.yama.ptrace_scope=1` - a process may only ptrace its own children.
  scope 3 (global disable) was considered but rejected: debuggers and
  proton-battleye have legitimate reasons to ptrace child processes. instead,
  apparmor profiles grant the `ptrace` permission explicitly to the specific
  applications that need it; everything else is blocked at the apparmor layer.

#### user namespaces: `pyria.kernel.userNamespaces`

pyria used to gate user namespaces per-application with
`kernel.unprivileged_userns_clone=1` plus
`kernel.apparmor_restrict_unprivileged_userns=1` /
`kernel.apparmor_restrict_unprivileged_unconfined=1`. the first two don't exist
on the kernels nixos ships: `unprivileged_userns_clone` is a
debian/linux-hardened patch, and `apparmor_restrict_unprivileged_userns` (the
global "unconfined can't create user namespaces" switch) is still an ubuntu-only
patch. the kernel ignored them and userns stayed fully open
(`user.max_user_namespaces` at its default, ~95k on a typical desktop).

the third is upstream, along with per-profile `userns` rules, but it only
registers while apparmor is an active LSM, which is why it looked missing on a
box booted without apparmor in `lsm=`. it's kept as
`pyria.security.apparmor.restrictUnconfined` (on with apparmor): unprivileged
unconfined processes can't `aa-exec`/`change_profile` into a more permissive
profile. the mainline route to ubuntu's global userns restriction is a bpf lsm
program on the `userns_create` hook that allows only listed executables, which
is on stronghold's roadmap.

now it's an honest on/off switch backed by `security.allowUserNamespaces`:
on for `"common"`, off for `"fortress"`. off means
`user.max_user_namespaces=0` for everyone. note root can raise the limit again
at runtime; this guards the step *before* root, which is where most recent
local privilege escalations start.

the limit binds root as well, so it also breaks the nix build sandbox. there's
no mainline knob that keeps userns for nix-daemon alone, so
`pyria.nix.localBuilds` makes the trade explicit:

only root and `@wheel` may talk to the nix daemon in every mode
(`nix.settings.allowed-users`, a `mkDefault`): it's a root service, and other
accounts have no business sending it derivations. add users or `"*"` back if
non-wheel accounts use nix. pyria also warns when
`nix.settings.trusted-users` lists anyone but root, since a trusted user can
have the daemon run code as root, which makes the account root without a
password (`pyria.nix.warnTrustedUsers = false` silences it).

- `"sandboxed"` - the nixos default. needs user namespaces.
- `"unsandboxed"` - the default when userns is off. builds run as nixbld
  users without a sandbox, which is where the `allowed-users` restriction
  matters most: untrusted users can't submit build code.
- `"none"` - no local builds at all (`max-jobs = 0`). build on another machine
  and copy the closure over (`nixos-rebuild --build-host`, deploy-rs, colmena).
  the strongest choice for a fortress machine.

#### anti-cheat: `pyria.kernel.eacCompat` (beta)

makes a configuration meet easy anti-cheat linux v2's requirements, relaxing
only what it and steam/proton need. to get a boot entry that runs it, use
`pyria.boot.eac` (page 3), which wraps this in an `eac` specialisation.

epic's list ("awesome gaming on linux without cheating", 2026-10-14), and
where each one is covered:

| eac v2 requires | how |
|---|---|
| kernel + modules signed by a well-known key | fedora's signed kernel and modules, `pkgs/fedora-eac` |
| tpm 2.0 enabled | firmware; `CONFIG_TCG_TPM` asserted |
| secure boot, well-known keys for this boot | fedora shim -> grub -> kernel, `pyria.boot.eac` |
| measured boot | fedora's grub measures kernel, initrd, cmdline |
| iommu on, passthrough off | `iommu=force iommu.passthrough=0` (always on) |
| lockdown integrity, set explicitly | `lockdown=integrity` instead of `confidentiality` |
| kexec explicitly disabled | `security.protectKernelImage` (always on) |
| bpf lsm loaded and active | `bpf` in `lsm=` (nixos default), asserted |

what changes against the normal configuration:

- **fedora's kernel instead of a nixpkgs one.** it's unpacked from koji's rpms
  and never modified (no stripping, no `rebuildImage`), so the signature
  fedora's build put on vmlinuz and every `.ko` survives. no
  `boot.extraModulePackages`, no `boot.kernelPatches`, no nvidia: none of them
  can be fedora-signed.
- **no apparmor.** fedora's kernel is built without it
  (`# CONFIG_SECURITY_APPARMOR is not set`); `pyria.security.apparmor`
  defaults to off and turning `security.apparmor` on is an assertion.
  landlock, yama, lockdown and bpf stay.
- `lockdown=integrity` instead of `confidentiality`. integrity still blocks
  unsigned modules, `/dev/mem`, kexec and hibernation.
- no hardened_malloc preload (it lands in every game process).
- user namespaces and 32-bit syscalls stay on even under `"fortress"`
  (pressure-vessel and the steam client need them).
- `sysctl.kernel.kexec_load_disabled=1` on the command line, the form the
  launcher's readiness check documents. the literal strings the launcher and
  game look for (`lockdown=integrity`, `iommu.passthrough=0`, `intel_iommu=on`
  even on amd, the kexec one) are each an assertion.
- **setuid pkexec comes back** (it's off elsewhere, pwnkit): eac's installer
  asks for root through it. `pyria.security.noSetuidWrappers` is an assertion.
- **fhs binaries run.** the launcher is an appimage (`programs.appimage` with
  binfmt), and it runs GE-Proton straight on the host, not inside steam's
  container, so nix-ld gets the libraries GE-Proton needs, 64- and 32-bit
  (`/lib/ld-linux.so.2` too). the list is GE-Proton's unresolved `NEEDED`
  entries plus what wine dlopens; see `kernel/eac-runtime.nix`.
- `systemd-sysext.service` is enabled, so an eac sysext image in
  `/var/lib/extensions` is merged again at every boot.
- `/usr/lib/systemd/system` and `/usr/local/bin` exist. nixos' `/usr` is
  writable, so eac installs the traditional way (binary in `/usr/local/bin`,
  units in `/usr/lib/systemd/system`) and expects those fhs directories to be
  there. with a root wiped at boot, persist them and `/var/lib/easyanticheat_eos`.

setting `userNamespaces = false`, `disableIa32 = true` or the hardened allocator
together with it is an assertion.

what eac v2 runs, as observed on the fortnite beta (2026-12-02): nothing of
epic's runs outside the game, only a systemd socket waits. on the first launch
its installer (via `systemd-run --user`, then pkexec) puts a closed-source
root service, `easyanticheat_eos`, onto the system with all capabilities and
no sandboxing. while the game runs that service loads seven bpf programs. six
are narrow lsm hooks that hide the game and the service from inspection, root
included, and track what code the game maps. **one logs every program started
on the whole system** (time, pid, uid, parent, full path) for as long as the
game runs. what the service does with that log isn't visible from outside.
all seven unload when the game exits. to remove eac:

```
sudo rm /var/lib/extensions/easyanticheat_eos.raw  # if it used a sysext
sudo rm -r /var/lib/easyanticheat_eos
sudo systemd-sysext refresh && sudo systemctl daemon-reload
```

fedora's kernel config is committed as `pkgs/fedora-eac/kernel.config`: nixos
reads kernel config at eval time, and the build refuses to finish if the
committed copy doesn't match the pinned rpm. **kernel security updates no
longer come from nixpkgs here**: run `pkgs/fedora-eac/update.sh` about weekly
(it pins the newest kernel, shim and grub2 from `f<release>-updates` and
refreshes the config), review the config diff, rebuild.

*network-specific sysctl params, these often apply to both ipv4 and ipv6*
- `tcp_rfc1337=1` - protects against TIME-WAIT assassination attacks.
- `tcp_syncookies=1` - prevents SYN floods.
- `tcp_timestamps=0` - disables TCP timestamps, which can aid fingerprinting.
- `accept/secure/send_redirects=0` - block all ICMP redirects, preventing
routing hijack attacks.
- `accept_source_route=0` - disables source routing.
- `rp_filter=2` - verifies that incoming packets could've come from where they
claim.
- `log_martians=1` - log packets with impossible source addresses.
- `net.ipv6.use_tempaddr=2` - uses temporary randomized addresses instead of
mac-derived addresses.
- `net.ipv6.accept_ra=0` - don't accept router advertisements, which can
redirect all traffic.

### `"fortress"` kernel configurations

> note: expect a system slowdown of 50-75% while using this kernel
> configuration. disabling SMT and enabling full slab debug each carry
> 30-50% performance hits individually.

everything in `"common"`, *and*

#### kernel parameters

- `slab_debug=FZP` - upgrades common's `ZP` to `FZP`, adding full consistency
checks on every slab allocation. do not pass go, immediately lose 50-70% of
your system performance.
- `nosmt` - completely disable simultaneous multithreading. do not pass go,
immediately lose 30-50% of your cpu performance.
- `mds=full,nosmt` - mitigates MDS with explicit buffer flushes on every
kernel → user transition; nosmt reduces the performance cost of this.
- `l1tf=full,nosmt` - mitigates L1 terminal faults (Foreshadow), flushing the
L1 data cache on each kernel → user transition; nosmt reduces the cost.
- `ia32_emulation=0` (`pyria.kernel.disableIa32`, default on only here) -
removes the 32-bit syscall entry points, a recurring source of kernel bugs.
breaks every 32-bit program: steam's client, the 32-bit half of proton/wine,
older games. can be turned on outside fortress too.

#### sysctl parameters

- `kernel.yama.ptrace_scope=3` - nobody can ptrace *anything*, overriding
  common's apparmor-delegated scope 1. no exceptions.
- `user.max_user_namespaces=0` (`userNamespaces` defaults to off here) - no
  user namespaces for anyone. no browser sandboxes, flatpak or proton, and nix
  builds run without the sandbox. no exceptions.

`nosmt` above now comes from `security.allowSimultaneousMultithreading = false`.

### blocked modules

`pyria.kernel.blockedModules` lists modules that have fallen out of mainstream
use, have large attack surfaces, and keep collecting CVEs:
```
  "dccp" "sctp" "rds" "rds_tcp" "tipc"
  "n-hdlc" "ax25" "netrom" "x25"
  "rose" "decnet" "econet" "af_802154"
  "ipx" "appletalk" "atm" "can"
  "rxrpc" "algif_aead"
  "esp4" "esp6"
```
each one is blacklisted *and* gets a modprobe `install` line that fails. a
blacklist alone only stops autoloading through the module's aliases (a
`socket()` for its protocol family); it doesn't stop `modprobe sctp` or the
module coming in as a dependency. `algif_aead`'s siblings `algif_hash` and
`algif_skcipher` are deliberately not on the list: iwd, bluez and cryptsetup's
luks2 keyslot handling use them. to get a module back, replace the list:
`lib.remove "can" options.pyria.kernel.blockedModules.default`.

## page 2: hardening userspace

### subsection 0: auditing

`pyria.security.audit` (on with `pyria.security.enable`) turns on the kernel
audit subsystem and auditd. `pyria.security.audit.level` picks how much it
records:

- `"minimal"` - writes to passwd/shadow/group/gshadow/sudoers, kernel module
  load/unload, kexec, and setting the clock. near-silent on a healthy system.
- `"standard"` (default) - minimal, plus every command a real login (auid
  &ge; 1000) runs as root, uid/gid/capability changes and clock adjustments
  they make, and writes to `/root/.ssh`. the trail you want after a
  compromise, at a volume a desktop can keep.
- `"verbose"` - standard, plus every `execve` and `socket()` by anyone.
  thousands of records a minute; for servers with a log shipper or short
  investigations.

every rule carries a key (`ausearch -k root-exec`), exec rules cover
`execveat` too, and every syscall rule gets a 32-bit (`arch=b32`) variant
unless `disableIa32` removed that entry point, with the names the 32-bit table
uses (`setuid32`, `clock_settime64`, ...). the one exception is kexec, which
libaudit can't name on i386 and which is disabled anyway. chrony's routine
`adjtimex` calls aren't logged.

the login-based rules can't see a compromised daemon (services have no audit
login id), and logging every root exec by a service would drown the log. so
`standard` also records the one thing a service account has no routine reason
to do: come out of an `execve` as root when it didn't go in as root (su, sudo,
pkexec, any setuid binary), under the key `daemon-escalation`.

`pyria.security.audit.immutable` (opt-in) locks the rules after loading
(`-e 2`): nobody, root included, can change them or switch auditing off until
the next boot. cost: a rebuild that changes audit rules needs a reboot to take
effect. this module existed before but was never
imported, so none of it ran; the old `/sbin/insmod` style watches were replaced
with syscall rules, since nothing lives in `/sbin` on nixos.

### subsection 0.25: system defaults

on with `pyria.security.enable`, every one `mkDefault` so it can be overridden:

- **no boot menu editor** (`boot.loader.systemd-boot.editor = false`). the
systemd-boot editor lets anyone at the keyboard add `init=/bin/sh` to the kernel
command line and get root. cost: you can't fix a bad kernel param at boot; pick
an older generation instead. lanzaboote users aren't affected either way.
- **no initrd emergency shell** (`boot.initrd.systemd.emergencyAccess = false`).
stage 1 failing no longer drops to a root prompt. cost: a broken initrd needs a
rescue usb.
- **no setuid pkexec** (`security.polkit.enablePkexecWrapper = false`). pkexec
was "pwnkit" (cve-2021-4034); polkit itself keeps working over d-bus.
- **stronger password hashing** (`security.loginDefs` `YESCRYPT_COST_FACTOR = 8`,
up from 5). yescrypt and `UMASK 077` were already the nixpkgs defaults, so
there's no extra umask option. each step roughly doubles hashing time, slowing
offline cracking of a leaked `/etc/shadow`. it only applies to passwords set
with `passwd`/`chpasswd`, not `users.users.*.hashedPassword`.
- **d-bus apparmor mediation, opt-in** (`pyria.security.apparmor.dbusMediation`).
profiles can restrict who a program talks to on the bus, not just which files it
opens, but only under dbus-daemon: nixpkgs builds dbus-broker (the nixos
default) without its `apparmor` meson option and without libapparmor. turning
it on moves the system bus to dbus-daemon with `services.dbus.apparmor =
"enabled"`. it's off by default because the profiles pyria loads don't carry
d-bus rules worth enforcing yet, broker is what nixos tests against, switching
the bus implementation takes a reboot, and dbus-daemon's setuid launch helper
can't coexist with `noSetuidWrappers` (an assertion).
- **apparmor unconfined restriction** (`pyria.security.apparmor.restrictUnconfined`,
on with apparmor). sets the upstream `kernel.apparmor_restrict_unprivileged_unconfined=1`,
so unprivileged unconfined processes can't switch into another profile with
`aa-exec`/`change_profile`. turn it off if users rely on `aa-exec`.
- **sudo-rs, wheel-only** (`pyria.security.escalation`, default `"sudo-rs"`).
the memory-safe rewrite, and non-wheel users can't execute it at all, so bugs in
argument parsing ("baron samedit", cve-2021-3156 in the original) are out of
their reach. `"sudo"` keeps the original (also wheel-only). `"run0"` is
systemd's: no setuid binary at all, it goes through polkit and runs the command
as a transient unit. setuid escalation is meant to go away, so run0 is the
direction to move in; `pyria.security.sudoShim.enable` gives it a `sudo`
command (nixpkgs' run0 shim, or `sudoShim.package`, e.g. pyria.rs'
`pyria-sudo` once it ships).
- **authenticated time** (`pyria.security.nts`). chrony with NTS against
time.cloudflare.com, nts.netnod.se and ptbtime1.ptb.de replaces timesyncd's
plain ntp, which anyone on-path can spoof. a moved clock resurrects expired
certificates and confuses totp and logs. chrony never selects an
unauthenticated source (`authselectmode require`) and needs
`pyria.security.nts.minSources` (2) servers to agree before it moves the clock.
cost: outbound tcp 4460 (nts key exchange) plus udp 123 to those servers; with
an egress firewall, allow both or the clock stops being disciplined. it
doesn't fall back to plain ntp.
- **dns over tls** (`pyria.security.network.dot`). systemd-resolved becomes the
system resolver with `DNSOverTLS=yes` and `DNSSEC=true` for every domain,
against `pyria.security.network.dot.servers` (quad9 by default). no plaintext
fallback: on a network that blocks tcp 853, names stop resolving, and strict
dnssec trips over captive portals and badly signed zones. tailscale's magicdns
keeps working, since tailscaled turns both off for its own link.
`pyria.security.network.tailscale.enable` opens tailscale's udp port.
- **sshd defaults** (`pyria.security.ssh.harden`). where `services.openssh` is
enabled: no password or keyboard-interactive logins, three attempts per
connection, a 30 second login window. root login stays at the nixpkgs default
(key only), because deploy tools depend on it. put a key in place before this
reaches a machine you log into with a password.
- **hardened allocator, with exemptions** (`pyria.security.allocator`).
hardened_malloc is preloaded into every process. chromium, electron apps and
some games crash or crawl under it; list those in
`pyria.security.allocator.exempt` and pyria installs them wrapped, so their
binaries and `.desktop` entries start in a mount namespace where the preload
file is empty. for packages installed elsewhere (home-manager, a user profile)
the wrapper is `pyria.lib.exemptFromAllocator pkgs <package>`. it uses
bubblewrap: user namespaces are required (an assertion under `"fortress"`), and
the program runs with `no_new_privs`, so setuid helpers don't work inside it.
- **apparmor.nix's overlay only with apparmor**. an overlay can replace any
package, so the one from the `apparmor-nix` input is applied only while
`security.apparmor.enable` is on.
- **unencrypted swap warning** (`pyria.security.swap.warnUnencrypted`). swap
holds whatever was paged out, keys included. `swapDevices` is yours, so pyria
warns about raw `/dev/...` partitions that aren't `randomEncryption`'d or behind
`/dev/mapper` rather than rewriting them (swap files and luks are left alone).
`randomEncryption` costs hibernation, which `pyria.kernel` already blocks.
`pyria.security.swap.zram` (opt-in) uses zram instead: compressed swap that
never touches the disk.

### subsection 0.5: opt-in knobs

these never follow `pyria.enable`, because each of them breaks something on an
ordinary interactive machine:

- `pyria.security.lockKernelModules` - `modules_disabled=1` once boot settles.
  hardware plugged in later only works if its driver is in `boot.kernelModules`.
- `pyria.security.noSetuidWrappers` - zero setuid/setgid binaries (no sudo, su,
  passwd, ping, fusermount, ...) and dbus-broker instead of dbus-daemon (which
  costs apparmor d-bus mediation, see above). only
  for machines administered as root over a separate channel such as
  tailscale ssh; anywhere else it locks you out. `escalation` is ignored here.
- `pyria.security.usbguard` - usb default-deny against badusb / rubber-ducky
  devices. devices plugged in when usbguard starts are allowed (so turning it on
  can't lock out your keyboard), anything plugged in later is blocked. write a
  real policy with `usbguard generate-policy` into `services.usbguard.rules`.
  cost: every new device needs a rule.
- `pyria.security.immutableEtc` - `/etc` is a read-only overlay built from your
  config (`system.etc.overlay.mutable = false`), with static users (userborn,
  `users.mutableUsers = false`). nothing, root included, can edit `/etc` at
  runtime, so persistence via a modified config or a new account is gone.
  cost: no `passwd`/`useradd`, every change is a rebuild. on tmpfs-root setups
  `/var/lib/nixos` must be persisted (userborn keeps passwd/group there), or
  uids get reassigned on every boot.
- `pyria.security.hidepid` (experimental) - `/proc` mounted with
  `hidepid=invisible`: a user sees only their own processes. members of the
  `proc` group are exempt, and logind, polkit and rtkit are put in it. systemd
  doesn't support this system-wide, and anything else that inspects other
  users' processes needs the group too.
- `pyria.security.noexec.shm` / `pyria.security.noexec.tmp` - `/dev/shm` and a
  tmpfs `/tmp` mounted `noexec` (both are already `nosuid,nodev`), so the two
  world-writable scratch directories can't be used to drop and run a payload.
  cost: jits and emulators that map executable shm files, and installers or
  appimages that run out of `/tmp`. pyria mounts `/tmp` itself for this, so
  `boot.tmp.useTmpfs` must be off. nix builds aren't affected.
- `pyria.services.<name>.harden` - a systemd sandboxing baseline for a named
  service: read-only system and home (`ProtectSystem=strict`, `ProtectHome`),
  `NoNewPrivileges`, no capabilities at all (`CapabilityBoundingSet=`), private
  tmp and devices, kernel/clock/hostname protection, `/proc` reduced to the
  service's own processes (`ProtectProc`, `ProcSubset=pid`), no namespaces,
  `MemoryDenyWriteExecute`, a `@system-service` syscall filter, inet/unix
  sockets only, umask 077. all `mkDefault`, so the service's own module wins
  where it disagrees. the ones most often loosened are `ProtectSystem` (add
  `ReadWritePaths`), `MemoryDenyWriteExecute` (anything with a jit: node, java,
  .net, some transcoders), `CapabilityBoundingSet` (a port below 1024 needs
  `CAP_NET_BIND_SERVICE`) and `ProcSubset` (runtimes that read `/proc/cpuinfo`
  or `/proc/meminfo`). a name with no such service fails an
  assertion.
- `pyria.services.<name>.maxExposure` - fail the build if `systemd-analyze
  security` rates the service above this score (0-10). set it to the score you
  reach after hardening, and a later change to the service's module or your
  overrides can't quietly loosen it. checked offline against the generated
  unit, inside bubblewrap (the build machine needs user namespaces).

### subsection a: global permissions via apparmor

one of the biggest barriers to nix adoption within the security space, by my
estimate, has likely been the lack apparmor compatibility with nix. fixing this
is a work-in-progress in the realm of adopting apparmor's implicit path 
priority system to work with non-fhs filesystems and making its dfa segments 
more efficient. our `apparmor.nix` flake provides a mediocre patch while we
work on patches to apparmor and apparmor.d that we'll be working on adding
upstream.

pyria uses whatever its `apparmor-nix` input offers. if the input exports
`nixosModules.default` (apparmor.nix's `security.apparmor.apparmor-d` module:
upstream apparmor.d with exact store-path attachments and a build-time overlap
check), pyria imports it and enables it through
`pyria.security.apparmor.apparmorD`; configure everything else on that module.
with the older layout pyria falls back to its `apparmor-d-nix` package, and with
no input it loads no extra profiles.

### subsection b: kernel-enforced permission isolation via stronghold \[WIP]

firejail looks like a good isolation application, sure, but it fails at some
critical points; it's a setuid binary, for one, it has a long history of 
relevant CVEs in that regard. it also uses UID 0 as the user id within the
namespace it creates, leaving users open to namespace escape vulnerabilities.

our solution for this is a new application called "stronghold". it's completely
compatible with firejail profiles, enforced at the kernel level, and it pairs 
more than well with apparmor, IMA, and fs-verity.

it's currently in the works, you can check back soon to see progress!

## page 3: hardening the boot process and securing data at rest.

### anti-cheat boot entry: `pyria.boot.eac` (beta)

```nix
pyria.boot.enable = true;      # lanzaboote, your own keys: still the default
pyria.boot.eac.enable = true;  # + specialisation.eac and a "Pyria EAC" entry
# anything only the gaming boot needs merges into the same specialisation
specialisation.eac.configuration.programs.steam.enable = true;
```

eac v2 only checks the keys that verified *the boot it runs in*, so your own
keys keep booting everything else. the `eac` specialisation gets
`pyria.kernel.eacCompat` (and forces userns on, ia32 on, allocator off,
apparmor off, whatever the main configuration chose), and after lanzaboote's
installer runs, pyria installs a second chain on the esp:

```
firmware -> \EFI\fedora\shimx64.efi   (microsoft uefi ca)
         -> \EFI\fedora\grubx64.efi   (fedora secure boot ca)
         -> \EFI\pyria-eac\*-bzImage  (fedora secure boot ca)
          + \EFI\pyria-eac\*-initrd   (nixos, unsigned, measured into pcr 9)
```

with one grub entry per generation (newest `configurationLimit`, default 3)
and a "Pyria EAC" firmware boot entry that's never added to BootOrder. pick it
in the firmware boot menu, or run `pyria-reboot-eac` (sets BootNext, reboots).
chainloading it from systemd-boot would put your own key into the chain, so
there's deliberately no such entry. lanzaboote still adds its own entry for
the specialisation; that one is signed by your key and won't satisfy eac.

before it works:

- **the microsoft uefi ca must be in db** (`sbctl enroll-keys --microsoft`),
  or the firmware won't load shim.
- **never enroll a machine owner key.** eac v2 requires every enrolled mok to
  be well-known, whichever entry you boot; your own keys belong in db.
  `mokutil --list-enrolled` should print nothing.
- tpm 2.0 and the iommu enabled in firmware.

to check a boot: `mokutil --sb-state`, `cat /sys/kernel/security/lockdown`
(`[integrity]`), `cat /sys/kernel/security/lsm` (has `bpf`), and the event log
(`tpm2_eventlog /sys/kernel/security/tpm0/binary_bios_measurements`) showing
shim, grub and the kernel. a failed check gets an error from eac, not a ban.

### future work

not implemented yet:

- **systemd-pcrlock / signed pcr policies** so tpm-bound luks survives
legitimate firmware and kernel updates instead of needing re-enrollment.
- **IPE + dm-verity store**: IPE is built into nixpkgs kernels since 6.12 and
can enforce "only execute from dm-verity volumes". with
`image.repart.verityStore` it gives kernel-enforced allowlisting of executables,
the nix-shaped replacement for IMA appraisal. no nixos module for IPE yet, and it
needs image-based updates instead of `nixos-rebuild`.

done: the `systemd-analyze security` check is `pyria.services.<name>.maxExposure`
(page 2).

## tests

`tests/` is a separate flake pinned to a nixpkgs revision. `tests/run.sh`
evaluates every profile in `tests/profiles.nix`, checks that each config in
`tests/must-fail.nix` is refused by an assertion and each in
`tests/must-fail-build.nix` fails its build check, and with `--vm` boots the
defaults, fortress and eacCompat profiles in qemu and checks the running
kernel (for eacCompat: that it's fedora's, that its signed modules load
without tainting it, and that apparmor is absent): cmdline, lockdown level, active lsms, sysctls, userns, audit rules,
nix daemon settings, the escalation tool, dns over tls and that a blocked
module can't be loaded. a fourth vm, `userspace`, boots the opt-ins a desktop
can live with and checks hidepid, the noexec mounts, locked audit rules, the
allocator exemption and the sshd defaults.

