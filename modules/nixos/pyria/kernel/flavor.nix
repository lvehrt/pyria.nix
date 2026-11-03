{ config, pkgs, lib, ... }:
let
  cfg = config.pyria.kernel;
  pkgMap = {
    "mainline" = pkgs.linuxPackages_latest;
    "lts" = pkgs.linuxPackages;
  };
in {
  config = lib.mkIf cfg.enable {
    # linux-hardened was removed from nixpkgs in 26.05 ("lack of
    # maintenance"), and the local build of it never had a real hash. an
    # unmaintained fork is worse than a patched mainline, so the hardening
    # that fork carried is approximated with kernel params + sysctls in
    # config.nix instead.
    assertions = [
      {
        assertion = cfg.flavor != "hardened";
        message = ''
          pyria.kernel.flavor = "hardened" is no longer supported: nixpkgs removed
          linux_hardened in 26.05. use "mainline" (the new default) or "lts".
        '';
      }
    ];
    boot.kernelPackages = lib.mkIf (cfg.flavor != "hardened") pkgMap.${cfg.flavor};
  };
}
