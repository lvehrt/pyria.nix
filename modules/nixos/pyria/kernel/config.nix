{ config, lib, ... }:

let
  cfg = config.pyria.kernel;
  fortress = cfg.config == "fortress";
  kernelParams = [
    # memory hardening
    "init_on_alloc=1"
    "init_on_free=1"
    "slab_nomerge"
    "randomize_kstack_offset=on"
    # amd sme; ignored on intel
    "mem_encrypt=on"
    "efi=disable_early_pci_dma"
    "page_alloc.shuffle=1"
    "kvm.nx_huge_pages=force"
    ## these used to be `hardened`+ only, but are now enabled by default.
    ## they have a minor performance impact, but the benefits far
    ## outweigh the cost.
    "spec_store_bypass_disable=on"


    # kernel hardening
    # also blocks hibernation, kexec and unsigned modules even for root.
    # eacCompat drops to integrity, see kernel/eac.nix
    (if cfg.eacCompat then "lockdown=integrity" else "lockdown=confidentiality")
    "vsyscall=none"
    "debugfs=off"
    "module.sig_enforce"
    "random.trust_cpu=off"
    "random.trust_bootloader=off"
    "oops=panic"
    # no writes to a block device while it's mounted (except by the fs
    # itself): blocks a class of fs-corruption exploits via the raw device
    "bdev_allow_write_mounted=0"

    # hardware hardening
    # vendor-neutral: iommu=force turns the iommu on for both vendors (amd's
    # is on by default anyway; "amd_iommu=on" isn't a value it accepts), and
    # intel_iommu=on covers kernels built without INTEL_IOMMU_DEFAULT_ON
    "iommu=force"
    "intel_iommu=on"
    "iommu.strict=1"
    "iommu.passthrough=0"
    "spectre_v2=on"

    # ima_appraise=enforce / ima_appraise_tcb / ima_hash used to live here.
    # they did nothing: nixpkgs builds with IMA but without IMA_APPRAISE, and
    # the nix store can't carry the security.ima xattrs appraisal reads. the
    # nix-shaped equivalent is IPE (built into nixpkgs kernels since 6.12)
    # enforcing dm-verity, see the readme.
  ]
  ++ lib.optionals (!fortress) [
    "mds=full"
    "slab_debug=ZP"
  ]
  ++ lib.optionals cfg.disableIa32 [
    "ia32_emulation=0"
  ]
  ++ lib.optionals fortress [
    "slab_debug=FZP"
    "mds=full,nosmt"
    "l1tf=full,nosmt"
  ];
  # apparmor=1 used to be appended here; the nixos apparmor module already
  # adds it and puts apparmor into security.lsm (-> lsm=), which is what
  # actually gets it stacked.
  commonConfig = {
    "kernel.kptr_restrict" = 2;
    "kernel.dmesg_restrict" = 1;
    "kernel.randomize_va_space" = 2;
    # kexec_load_disabled comes from security.protectKernelImage below, and
    # core dumps are handled by systemd.coredump: nixos has no /bin/false for
    # the old core_pattern pipe, and systemd-coredump owns that sysctl.
    "kernel.printk" = "3 3 3 3";
    "kernel.sysrq" = 4;
    # oops=panic already panics on the first oops; these catch the softer
    # path, an exploit that brute-forces through repeated WARN()s or oopses
    # in a context that doesn't panic. 100 is far above what a healthy
    # machine ever logs.
    "kernel.warn_limit" = 100;
    "kernel.oops_limit" = 100;
    # 1 = io_uring restricted to CAP_SYS_ADMIN / io_uring_group members.
    # ("kernel.io_uring" is not a real sysctl; io_uring_disabled is the knob.)
    "kernel.io_uring_disabled" = 1;
    "kernel.perf_event_paranoid" = 3;
    "kernel.yama.ptrace_scope" = 1;
    "kernel.unprivileged_bpf_disabled" = 1;
    "net.core.bpf_jit_harden" = 2;
    "net.ipv4.tcp_syncookies" = 1;
    "net.ipv4.tcp_timestamps" = 0;
    "net.ipv4.tcp_rfc1337" = 1;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_source_route" = 0;
    "net.ipv4.conf.default.rp_filter" = 2;
    "net.ipv4.conf.default.secure_redirects" = 0;
    "net.ipv4.conf.default.send_redirects" = 0;
    "net.ipv4.conf.default.log_martians" = 1;   
    "net.ipv6.conf.default.accept_redirects" = 0;
    # net.ipv6.conf.default.use_tempaddr is NOT set here: nixpkgs defines it
    # at normal priority from networking.tempAddresses
    # (tasks/network-interfaces.nix), so setting it directly is a duplicate
    # definition error. It's driven via that option below instead.
    "net.ipv6.conf.default.accept_ra" = 0;
    "net.ipv6.conf.all.accept_ra" = 0;
    "net.ipv4.conf.all.secure_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv4.conf.all.log_martians" = 1;
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.all.accept_source_route" = 0;
    "net.ipv4.conf.all.rp_filter" = 2;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.all.use_tempaddr" = 2;
    "net.ipv6.conf.all.accept_source_route" = 0;
    "fs.protected_hardlinks" = 1;
    "fs.protected_symlinks" = 1;
    "fs.protected_regular" = 2;
    "fs.protected_fifos" = 2;
    "fs.suid_dumpable" = 0;
    "vm.unprivileged_userfaultfd" = 0;
    "vm.mmap_rnd_bits" = 32;
    "vm.mmap_rnd_compat_bits" = 16;
    "vm.mmap_min_addr" = 65536;
    "vm.swappiness" = 1;
    "dev.tty.ldisc_autoload" = 0;
  };
  # the old apparmor-gated userns setup (unprivileged_userns_clone +
  # apparmor_restrict_unprivileged_userns/_unconfined) was a no-op: those
  # sysctls only exist on debian/linux-hardened and ubuntu kernels, not on
  # the mainline kernels nixos ships, so userns stayed fully open. userns
  # is now controlled by pyria.kernel.userNamespaces instead.
  fortressConfig = lib.optionalAttrs fortress {
    "kernel.yama.ptrace_scope" = 3;
  };
  sysctl = commonConfig // fortressConfig;

in {
  config = lib.mkIf cfg.enable {
    boot.kernelParams = kernelParams;
    boot.kernel.sysctl = sysctl;

    # nixos-native switches, so their assertions and side effects come along
    security.protectKernelImage = true; # kexec_load_disabled + nohibernate
    security.forcePageTableIsolation = true; # pti=on
    # fortress only: nosmt halves usable threads, see readme
    security.allowSimultaneousMultithreading = !fortress;

    # off = user.max_user_namespaces=0. the nix build sandbox needs userns,
    # so it has to go too; builds then run unsandboxed, which is a real
    # trade-off on a machine that builds untrusted derivations.
    security.allowUserNamespaces = cfg.userNamespaces;
    nix.settings.sandbox = lib.mkIf (!cfg.userNamespaces) (lib.mkDefault false);

    # no core dumps anywhere: they can hold keys, tokens, decrypted data
    systemd.coredump.settings.Coredump = {
      Storage = "none";
      ProcessSizeMax = 0;
    };

    # IPv6 privacy extensions. "default" is the enum value that maps to
    # use_tempaddr = 2 (generate temporary addresses AND prefer them as source);
    # "enabled" is only 1, which generates but does not prefer them.
    networking.tempAddresses = lib.mkDefault "default";
    boot.blacklistedKernelModules = [
      "dccp" "sctp" "rds" "tipc"
      "n-hdlc" "ax25" "netrom" "x25"
      "rose" "decnet" "econet" "af_802154"
      "ipx" "appletalk" "atm" "can"
      # good lord there are lots of zerodays these days
      "rxrpc" "algif_aead" "rds" "rds_tcp"
      # these are technically for protocol encryption but they're so 
      # vulnerable and neither mullvad nor tailscale use them, and if
      # you're using something that does, you should probably be using
      # something else.
      "esp4" "esp6" 
    ];
    boot.initrd.kernelModules = [ "jitterentropy_rng" ];
  };
}