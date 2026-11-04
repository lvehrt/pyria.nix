{ config, lib, ... }:
let
  cfg = config.pyria.security;
  shim = cfg.sudoShim;
in
{
  config = lib.mkIf (cfg.enable && !cfg.noSetuidWrappers) (lib.mkMerge [
    {
      # only wheel can even execute the binary, so a bug in sudo's argument
      # parsing (cve-2021-3156 "baron samedit") isn't reachable by other users
      security.sudo.execWheelOnly = lib.mkDefault true;
      assertions = [
        {
          assertion = shim.enable -> cfg.escalation == "run0";
          message = ''
            pyria.security.sudoShim needs pyria.security.escalation = "run0":
            the shim replaces a setuid sudo, it can't sit next to one.
          '';
        }
      ];
    }
    (lib.mkIf (cfg.escalation == "sudo-rs") {
      security.sudo.enable = lib.mkDefault false;
      security.sudo-rs.enable = true;
      security.sudo-rs.execWheelOnly = lib.mkDefault true;
    })
    (lib.mkIf (cfg.escalation == "run0") {
      security.sudo.enable = lib.mkDefault false;
      security.run0.enable = true;
    })
    (lib.mkIf (cfg.escalation == "run0" && shim.enable) {
      security.run0.sudo-shim.enable = shim.package == null;
      environment.systemPackages = lib.optional (shim.package != null) shim.package;
    })
  ]);
}
