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
    };
  };
}
