{ config, lib, ... }:
{
  services.resolved = lib.mkIf (config.pyria.security.network.dot.enable) {
    # the settings below are inert unless resolved is the system resolver.
    # networkmanager picks it up on its own once it's enabled.
    enable = lib.mkDefault true;
    settings.Resolve = {
      DNSOverTLS = "yes";
      DNSSEC = "true";
      Domains = [ "~." ];
      DNS = config.pyria.security.network.dot.servers;
      FallbackDNS = [ "9.9.9.9#dns.quad9.net" ];
    };
  };
  assertions = [
    {
      assertion = config.pyria.security.network.dot.enable -> config.services.resolved.enable;
      message = ''
        pyria.security.network.dot needs systemd-resolved, but
        services.resolved.enable is forced off, so dns would silently stay
        in plaintext. enable resolved or turn pyria.security.network.dot off.
      '';
    }
  ];
  # tailscale's wireguard port. there used to be a networkd unit for
  # tailscale0 here as well (dns, ~ts.net, mtu): it only applied on networkd
  # hosts, its MTUBytes sat in [Network] where networkd ignores it, and
  # tailscaled already hands its link's dns and search domain to resolved
  # (and turns dot/dnssec off for that link, which magicdns doesn't speak).
  networking.firewall.allowedUDPPorts = lib.mkIf (config.pyria.security.network.tailscale.enable) [ config.services.tailscale.port ];
}