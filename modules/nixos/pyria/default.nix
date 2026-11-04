{ inputs, apparmor-nix, ... }:
{
  nixpkgs.overlays = [
    apparmor-nix.overlays.default
  ];
  imports = [
    ./options.nix
    ./kernel/config.nix
    ./kernel/flavor.nix
    ./kernel/eac.nix
    ./kernel/module-certs.nix
    ./security
  ];
}