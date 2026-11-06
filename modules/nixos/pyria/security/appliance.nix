{ config, lib, ... }:
let
  cfg = config.pyria.security;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.lockKernelModules {
      security.lockKernelModules = true;
    })
    (lib.mkIf cfg.noSetuidWrappers {
      security.enableWrappers = false;
      security.sudo.enable = false;
      # dbus-daemon needs a setuid launch helper, dbus-broker doesn't
      services.dbus.implementation = "broker";
    })
    (lib.mkIf cfg.usbguard {
      services.usbguard = {
        enable = true;
        implicitPolicyTarget = "block";
        # allow what's plugged in at boot so enabling this can't lock out
        # the keyboard; new devices need an explicit rule
        presentDevicePolicy = lib.mkDefault "allow";
        insertedDevicePolicy = "apply-policy";
      };
    })
    (lib.mkIf cfg.immutableEtc {
      system.etc.overlay.enable = true;
      system.etc.overlay.mutable = false;
      # passwd/shadow are generated, never edited. under an immutable /etc
      # userborn keeps them in /var/lib/nixos, which has to persist on
      # tmpfs-root setups or uids change on every boot.
      services.userborn.enable = true;
      users.mutableUsers = false;
    })
  ];
}
