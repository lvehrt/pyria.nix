{ inputs, apparmor-nix ? null, ... }:
let
  # apparmor.nix is optional. its newer layout exports nixosModules.default
  # (security.apparmor.apparmor-d.*, see security/apparmor.nix); the older
  # one only an overlay with apparmor-d-nix. use whatever the input offers.
  aa = if apparmor-nix == null then { } else apparmor-nix;
in
{
  nixpkgs.overlays = if aa ? overlays.default then [ aa.overlays.default ] else [ ];
  imports = [
    ./options.nix
    ./kernel/config.nix
    ./kernel/flavor.nix
    ./kernel/eac.nix
    ./kernel/module-certs.nix
    ./security
  ]
  ++ (if aa ? nixosModules.default then [ aa.nixosModules.default ] else [ ]);
}
