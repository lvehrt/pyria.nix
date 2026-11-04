{ lib, config, pkgs, ... }:
let
  cfg = config.pyria.security.apparmor;
  dbusImpl = config.services.dbus.implementation;
in
{
  config = lib.mkMerge [
    {
      security.apparmor.enable = cfg.enable;
      security.apparmor.killUnconfinedConfinables = cfg.strict;
      security.apparmor.packages = lib.optionals cfg.enable [ pkgs.apparmor-d-nix ];
    }
    (lib.mkIf (cfg.enable && cfg.dbusMediation) {
      # only dbus-daemon can mediate: nixpkgs builds dbus-broker without its
      # apparmor meson option (off upstream) and without libapparmor
      services.dbus.implementation = lib.mkDefault "dbus";
      # "enabled" = mediate when the kernel supports it
      services.dbus.apparmor = lib.mkDefault "enabled";
      assertions = [
        {
          assertion = !config.pyria.security.noSetuidWrappers;
          message = ''
            pyria.security.apparmor.dbusMediation needs dbus-daemon, whose
            setuid launch helper pyria.security.noSetuidWrappers removes.
          '';
        }
      ];
      warnings = lib.optional (dbusImpl == "broker") ''
        pyria: apparmor.dbusMediation is on but services.dbus.implementation
        is forced to "broker", which nixpkgs builds without apparmor support,
        so d-bus messages are not mediated.
      '';
    })
  ];
}
