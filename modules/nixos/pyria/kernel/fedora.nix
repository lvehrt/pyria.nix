{ lib, config, pkgs, ... }:
let
  cfg = config.pyria.kernel;
  fedora = pkgs.callPackage ../../../../pkgs/fedora-eac { };
  kernel = config.boot.kernelPackages.kernel;
in
{
  # under eacCompat the kernel is fedora's signed build (pkgs/fedora-eac), not a
  # nixpkgs one: easy anti-cheat v2 requires the kernel and every module to be
  # signed by a well-known key. the boot entry that gets it there through
  # fedora's shim and grub is pyria.boot.eac (pyria-boot/eac.nix).
  config = lib.mkIf (cfg.enable && cfg.eacCompat) {
    boot.kernelPackages = lib.mkForce fedora.kernelPackages;

    # nixos' default initrd modules that fedora's kernel doesn't build as
    # modules: autofs is builtin (as autofs4), ext2 is handled by ext4
    # (EXT4_USE_FOR_EXT2), pcips2 isn't built, xhci_pci_prom21 doesn't exist
    # in this kernel (xhci_pci is builtin). anything else missing still fails
    # the initrd build, on purpose: allowMissingModules would also hide a
    # storage driver your hardware needs.
    boot.initrd.availableKernelModules = lib.genAttrs [
      "autofs"
      "ext2"
      "pcips2"
      "xhci_pci_prom21"
    ] (_: lib.mkForce false);

    # nixos only checks system.requiredKernelConfig against kernels that
    # don't declare `features` (it assumes nixpkgs kernels have everything).
    # fedora's does declare them, so check the requirements here against the
    # committed copy of its config instead.
    assertions = map (req: {
      assertion = req.assertion kernel.config;
      message = "pyria.kernel.eacCompat: fedora's kernel lacks something nixos needs: ${req.message}";
    }) config.system.requiredKernelConfig;
  };
}
