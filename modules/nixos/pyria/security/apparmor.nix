{ lib, config, options, pkgs, ... }:
let
  cfg = config.pyria.security.apparmor;
  dbusImpl = config.services.dbus.implementation;
  hasModule = options.security.apparmor ? apparmor-d;
in
{
  config = lib.mkMerge [
    # only when pyria's apparmor is on: defining security.apparmor.enable =
    # false here would collide with a system that turns apparmor on itself
    # and merely imports pyria.
    (lib.mkIf cfg.enable {
      security.apparmor.enable = true;
      security.apparmor.killUnconfinedConfinables = cfg.strict;
      # legacy path: the old apparmor.nix overlay's prebuilt profile set
      security.apparmor.packages = lib.optionals (!cfg.apparmorD && pkgs ? apparmor-d-nix) [
        pkgs.apparmor-d-nix
      ];
    })
    {
      assertions = [
        {
          assertion = (cfg.enable && cfg.apparmorD) -> hasModule;
          message = ''
            pyria.security.apparmor.apparmorD needs apparmor.nix's nixos
            module (security.apparmor.apparmor-d). pass an apparmor-nix input
            that exports nixosModules.default, or import the module yourself.
          '';
        }
      ];
    }
    # interface with apparmor.nix: only security.apparmor.apparmor-d.enable is
    # set here; everything else (exclusions, state, fallback, overlaps) is
    # configured on that module directly.
    (lib.optionalAttrs hasModule {
      security.apparmor.apparmor-d.enable = lib.mkDefault (cfg.enable && cfg.apparmorD);
    })
    (lib.mkIf (cfg.enable && cfg.restrictUnconfined) {
      # upstream (not an ubuntu patch), but only present when apparmor is in lsm=
      boot.kernel.sysctl."kernel.apparmor_restrict_unprivileged_unconfined" = lib.mkDefault 1;
    })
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
