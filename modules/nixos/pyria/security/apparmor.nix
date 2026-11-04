{ lib, config, pkgs, ... }:
let
  cfg = config.pyria.security.apparmor;
in
{
  security.apparmor.enable = cfg.enable;
  security.apparmor.killUnconfinedConfinables = cfg.strict;
  security.apparmor.packages = lib.optionals cfg.enable [ pkgs.apparmor-d-nix ];
  # let apparmor profiles mediate d-bus messages too, not just files and
  # capabilities ("enabled" = only when the kernel supports it)
  services.dbus.apparmor = lib.mkIf cfg.enable (lib.mkDefault "enabled");
}
