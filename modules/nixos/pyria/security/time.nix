{ config, lib, ... }:
let
  cfg = config.pyria.security.nts;
in
{
  # plain ntp is unauthenticated: anyone on-path can shift the clock, which
  # breaks certificate expiry checks, totp, log timestamps and kerberos.
  # nts adds a tls-authenticated key exchange (tcp 4460) on top.
  # the chrony module already force-disables timesyncd.
  config = lib.mkIf cfg.enable {
    services.chrony = {
      enable = true;
      enableNTS = true;
      servers = lib.mkDefault cfg.servers;
      extraConfig = ''
        # never select an unauthenticated source, even one added later
        authselectmode require
        minsources ${toString cfg.minSources}
      '';
    };
    assertions = [
      {
        assertion = cfg.minSources <= lib.length config.services.chrony.servers;
        message = "pyria.security.nts.minSources (${toString cfg.minSources}) is more than the ${toString (lib.length config.services.chrony.servers)} configured time servers; the clock would never be set.";
      }
    ];
  };
}
