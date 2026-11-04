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

pyria's home-manager module is currently a simple subset of the nixos module,
only functionality that's relevant to a user's configuration is included. it
should work on any nix home-manager flake, and i use it on my non-nixos machine
to test that.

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
- `kernel.sysrq=4` - only allow `sync` sysrqs.
- `kernel.warn_limit=100` / `kernel.oops_limit=100` - panic after 100 kernel
WARN()s or oopses. `oops=panic` already panics on the first oops in most
contexts; these catch exploits that brute-force through repeated warnings or
oopses that don't panic. a healthy machine never gets near 100.
- `kernel.randomize_va_space=2` - full ASLR.
- `kernel.perf_event_paranoid=3` - `perf` events restricted to root only.
- `kernel.yama.ptrace_scope=1` - a process may only ptrace its own children.
  scope 3 (global disable) was considered but rejected: debuggers and
  proton-battleye have legitimate reasons to ptrace child processes. instead,
  apparmor profiles grant the `ptrace` permission explicitly to the specific
  applications that need it; everything else is blocked at the apparmor layer.

#### user namespaces: `pyria.kernel.userNamespaces`

pyria used to gate user namespaces per-application with
`kernel.unprivileged_userns_clone=1` plus
`kernel.apparmor_restrict_unprivileged_userns=1` /
`kernel.apparmor_restrict_unprivileged_unconfined=1`. none of those exist on the
kernels nixos ships: the first is a debian/linux-hardened patch, the other two
are an ubuntu kernel patch. the kernel ignored them and userns stayed fully
open (`user.max_user_namespaces` at its default, ~95k on a typical desktop).

now it's an honest on/off switch backed by `security.allowUserNamespaces`:
on for `"common"`, off for `"fortress"`. off means
`user.max_user_namespaces=0` for everyone, which also breaks the nix build
sandbox, so pyria sets `nix.settings.sandbox = false` (mkDefault) with it.
note root can raise the limit again at runtime; this guards the step *before*
root, which is where most recent local privilege escalations start.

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

### blacklisted modules

the following modules have been blacklisted; they've fallen out of mainstream
use, have large attack surfaces, and are often ripe with CVEs:
```
  "dccp" "sctp" "rds" "tipc"
  "n-hdlc" "ax25" "netrom" "x25"
  "rose" "decnet" "econet" "af_802154"
  "ipx" "appletalk" "atm" "can"
  "rxrpc" "algif_aead" "rds" "rds_tcp"
  "esp4" "esp6"
```

## page 2: hardening userspace

### subsection 0: auditing

`pyria.security.audit` (on with `pyria.security.enable`) turns on the kernel
audit subsystem and auditd, logging every `execve`, setuid/setgid/capset,
socket creation, module load/unload syscalls, and writes to `/etc/passwd`,
`/etc/shadow`, `/etc/sudoers` and `/root/.ssh`. this module existed before but
was never imported, so none of it ran. the old `/sbin/insmod` style watches
were replaced with syscall rules, since nothing lives in `/sbin` on nixos.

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
- **d-bus apparmor mediation** (`services.dbus.apparmor = "enabled"` when
apparmor is on and the bus is dbus-daemon). profiles can now restrict who a
program talks to on the bus, not just which files it opens. under dbus-broker
(`services.dbus.implementation = "broker"`, the nixos default and what
`noSetuidWrappers` selects) this is impossible: nixpkgs builds broker without its `apparmor` meson
option (off by default upstream) and without libapparmor, so pyria leaves the
setting alone and warns that bus mediation is lost. on a default system that
means the warning shows up: set `services.dbus.implementation = "dbus"` to
trade broker for mediation, or `pyria.security.apparmor.dbusWarning = false` to
accept the loss.
- **wheel-only sudo** (`security.sudo.execWheelOnly`). non-wheel users can't
execute sudo at all, so bugs in its argument parsing ("baron samedit",
cve-2021-3156) are out of their reach. `pyria.security.escalation` picks
`"sudo"` (default), `"sudo-rs"` (memory-safe rewrite, also wheel-only) or
`"run0"` (systemd's, no setuid binary at all, goes through polkit).
- **authenticated time** (`pyria.security.nts`). chrony with NTS against
time.cloudflare.com, nts.netnod.se and ptbtime1.ptb.de replaces timesyncd's
plain ntp, which anyone on-path can spoof. a moved clock resurrects expired
certificates and confuses totp and logs. cost: needs outbound tcp 4460 for the
nts key exchange, and a different set of servers than the nixos pool.
- **unencrypted swap warning** (`pyria.security.swap.warnUnencrypted`). swap
holds whatever was paged out, keys included. `swapDevices` is yours, so pyria
warns about raw `/dev/...` partitions that aren't `randomEncryption`'d or behind
`/dev/mapper` rather than rewriting them (swap files and luks are left alone).
`randomEncryption` costs hibernation, which `pyria.kernel` already blocks.
`pyria.security.swap.zram` (opt-in) uses zram instead: compressed swap that
never touches the disk.

### subsection 0.5: appliance knobs (opt-in only)

two options never follow `pyria.enable`, because they break interactive
machines:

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
- `pyria.services.<name>.harden` - a systemd sandboxing baseline for a named
  service: read-only system and home (`ProtectSystem=strict`, `ProtectHome`),
  `NoNewPrivileges`, private tmp and devices, kernel/clock/hostname protection,
  no namespaces, `MemoryDenyWriteExecute`, a `@system-service` syscall filter,
  inet/unix sockets only, umask 077. all `mkDefault`, so the service's own module
  wins where it disagrees. the two most often loosened are `ProtectSystem`
  (add `ReadWritePaths`) and `MemoryDenyWriteExecute` (anything with a jit:
  node, java, .net, some transcoders). a name with no such service fails an
  assertion.

### subsection a: global permissions via apparmor

one of the biggest barriers to nix adoption within the security space, by my
estimate, has likely been the lack apparmor compatibility with nix. fixing this
is a work-in-progress in the realm of adopting apparmor's implicit path 
priority system to work with non-fhs filesystems and making its dfa segments 
more efficient. our `apparmor.nix` flake provides a mediocre patch while we
work on patches to apparmor and apparmor.d that we'll be working on adding
upstream.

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

future work, not implemented yet:

- **systemd-pcrlock / signed pcr policies** so tpm-bound luks survives
legitimate firmware and kernel updates instead of needing re-enrollment.
- **IPE + dm-verity store**: IPE is built into nixpkgs kernels since 6.12 and
can enforce "only execute from dm-verity volumes". with
`image.repart.verityStore` it gives kernel-enforced allowlisting of executables,
the nix-shaped replacement for IMA appraisal. no nixos module for IPE yet, and it
needs image-based updates instead of `nixos-rebuild`.
- **a `systemd-analyze security` check** that fails the build when a service's
exposure score regresses, to keep `pyria.services.*.harden` honest.

