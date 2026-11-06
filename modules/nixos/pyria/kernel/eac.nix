{ config, lib, ... }:
# pyria.kernel.eacCompat: the relaxations live next to what they relax
# (lockdown in config.nix, the userns/ia32/allocator defaults in options.nix).
# this file only refuses combinations that would break anti-cheat anyway.
#
# what's known vs assumed: steam/proton need user namespaces
# (pressure-vessel) and 32-bit syscalls (the steam client). that integrity
# lockdown is enough for eac v2 is the working assumption from the original
# wip; epic hasn't published what its linux kernel-side checks need.
let
  cfg = config.pyria.kernel;
in
{
  imports = [ ./fedora.nix ];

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
    ];
  };
}
