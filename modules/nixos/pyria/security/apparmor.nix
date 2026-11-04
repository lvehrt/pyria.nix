{ lib, config, pkgs, ... }:
let
  cfg = config.pyria.security.apparmor;
  dbusImpl = config.services.dbus.implementation;
in
{
  security.apparmor.enable = cfg.enable;
  security.apparmor.killUnconfinedConfinables = cfg.strict;
  security.apparmor.packages = lib.optionals cfg.enable [ pkgs.apparmor-d-nix ];
  # let apparmor profiles mediate d-bus messages too, not just files and
  # capabilities ("enabled" = only when the kernel supports it). only
  # dbus-daemon can: nixpkgs builds dbus-broker without its apparmor meson
  # option (off upstream) and without libapparmor, so under broker the
  # setting is silently ignored.
  services.dbus.apparmor = lib.mkIf (cfg.enable && dbusImpl == "dbus") (lib.mkDefault "enabled");
  warnings = lib.optional (cfg.enable && cfg.dbusWarning && dbusImpl == "broker") ''
    pyria: the d-bus bus is dbus-broker (the nixos default, and what
    pyria.security.noSetuidWrappers picks), which nixpkgs builds without
    apparmor support, so d-bus messages are not apparmor-mediated. file and
    capability confinement still apply. set services.dbus.implementation =
    "dbus" to get d-bus mediation, or pyria.security.apparmor.dbusWarning =
    false to silence this.
  '';
}
