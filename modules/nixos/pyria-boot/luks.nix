{ config, lib, ... }:
let
  cfg = config.pyria.boot;
in
{
  config = lib.mkIf (cfg.enable && cfg.luks.enable) {
    assertions = [
      {
        assertion = cfg.luks.mode == "standard";
        message = ''
          pyria.boot.luks.mode = "hybrid" isn't implemented yet: the device
          would be unlocked with the passphrase alone, exactly like
          "standard". set it back to "standard" until hybrid enrollment lands.
        '';
      }
    ];
    # stage 1 is always systemd now (the scripted initrd was removed), so
    # boot.initrd.systemd.enable no longer needs (or accepts) setting
    boot.initrd.luks.devices.${cfg.luks.name} = {
      device = cfg.luks.device;
    };
  };
}
