{ config, lib, ... }:
# pyria.kernel.eacCompat: the relaxations live next to what they relax
# (lockdown in config.nix, the userns/ia32/allocator/apparmor defaults in
# options.nix), the kernel swap in fedora.nix. this file only refuses
# combinations that would break anti-cheat anyway.
#
# epic's list for easy anti-cheat linux v2 ("awesome gaming on linux without
# cheating", 2026-10-14):
#   1. kernel + modules signed by a well-known key   -> fedora.nix, asserts below
#   2. tpm 2.0 enabled                                -> firmware, TCG_TPM below
#   3. secure boot, well-known keys for this boot     -> pyria.boot.eac (shim)
#   4. measured boot                                  -> fedora's grub measures
#   5. iommu on, passthrough off                      -> config.nix, assert below
#   6. lockdown=integrity, set explicitly at boot     -> config.nix, assert below
#   7. kexec explicitly disabled                      -> protectKernelImage +
#                                                        cmdline, eac-runtime.nix
#   8. bpf lsm loaded and active                      -> security.lsm, assert below
# steam/proton additionally need user namespaces (pressure-vessel) and 32-bit
# syscalls (the steam client).
let
  cfg = config.pyria.kernel;
  kernel = config.boot.kernelPackages.kernel;
  params = config.boot.kernelParams;
  needConfig = [
    "BPF_LSM"
    "SECURITY_LOCKDOWN_LSM"
    "MODULE_SIG"
    "TCG_TPM"
  ];
in
{
  imports = [
    ./fedora.nix
    ./eac-runtime.nix
  ];

  config = lib.mkIf (cfg.enable && cfg.eacCompat) {
    assertions = [
      {
        assertion = cfg.userNamespaces;
        message = ''
          pyria.kernel.eacCompat needs pyria.kernel.userNamespaces = true:
          steam's pressure-vessel runtime (and so proton) runs every game
          inside a user namespace.
        '';
      }
      {
        assertion = !cfg.disableIa32;
        message = ''
          pyria.kernel.eacCompat conflicts with pyria.kernel.disableIa32: the
          steam client and proton's 32-bit side need 32-bit syscalls.
        '';
      }
      {
        assertion = !config.pyria.security.allocator.enable;
        message = ''
          pyria.kernel.eacCompat conflicts with pyria.security.allocator.enable:
          hardened_malloc is preloaded into every process, games included.
        '';
      }
      {
        assertion = config.boot.extraModulePackages == [ ];
        message = ''
          pyria.kernel.eacCompat runs fedora's signed kernel, and eac v2 requires
          every module to be signed by a well-known key. nixpkgs-built modules
          (boot.extraModulePackages) aren't, and module.sig_enforce would
          refuse them anyway. drop them for this configuration.
        '';
      }
      {
        assertion = !(lib.elem "nvidia" config.services.xserver.videoDrivers);
        message = ''
          pyria.kernel.eacCompat can't use the nvidia driver: eac v2 requires
          out-of-tree modules to be built and signed by an organisation with a
          well-known key, and fedora doesn't ship nvidia's.
        '';
      }
      {
        assertion = config.security.apparmor.enable -> kernel.config.isYes "SECURITY_APPARMOR";
        message = ''
          pyria.kernel.eacCompat: fedora's kernel is built without apparmor
          (CONFIG_SECURITY_APPARMOR is not set), so security.apparmor.enable
          would do nothing. turn it off for this configuration.
        '';
      }
      {
        assertion = lib.elem "bpf" config.security.lsm;
        message = ''
          pyria.kernel.eacCompat needs "bpf" in security.lsm: eac v2 loads its
          checks as bpf lsm programs and requires the bpf lsm to be active.
        '';
      }
      {
        assertion = config.security.protectKernelImage;
        message = ''
          pyria.kernel.eacCompat needs security.protectKernelImage: eac v2
          requires kexec to be disabled.
        '';
      }
    ]
    # the launcher and the game read these off /proc/cmdline as literal
    # strings: the game refuses to start without "intel_iommu=on" even on amd
    # cpus, where the parameter does nothing.
    ++ map (p: {
      assertion = lib.elem p params;
      message = "pyria.kernel.eacCompat: eac v2 looks for the literal kernel parameter ${p}, which is missing.";
    }) [
      "lockdown=integrity"
      "iommu.passthrough=0"
      "intel_iommu=on"
      "sysctl.kernel.kexec_load_disabled=1"
    ]
    ++ map (opt: {
      assertion = kernel.config.isYes opt;
      message = "pyria.kernel.eacCompat: eac v2 needs CONFIG_${opt}=y, which this kernel lacks.";
    }) needConfig;
  };
}
