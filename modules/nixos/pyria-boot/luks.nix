{ config, lib, ... }:
let
  cfg = config.pyria.boot;
in
{
  config = lib.mkIf (cfg.enable && cfg.luks.enable) {
    # stage 1 is always systemd now (the scripted initrd was removed), so
    # boot.initrd.systemd.enable no longer needs (or accepts) setting
    boot.initrd.luks.devices.${cfg.luks.name} = {
      device = cfg.luks.device;
    };
  };
}
