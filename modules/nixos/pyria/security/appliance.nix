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
  ];
}
