{ inputs, apparmor-nix ? null, ... }:
let
  # apparmor.nix is optional. its newer layout exports nixosModules.default
  # (security.apparmor.apparmor-d.*, see security/apparmor.nix); the older
  # one only an overlay with apparmor-d-nix. use whatever the input offers.
  aa = if apparmor-nix == null then { } else apparmor-nix;
in
{
  imports = [
    ./options.nix
    ./kernel/config.nix
    ./kernel/flavor.nix
    ./kernel/eac.nix
    ./kernel/module-certs.nix
    ./security
    # an overlay can replace any package, so apparmor.nix's only goes in when
    # apparmor is actually on (through pyria or set directly); a system that
    # turned the feature off doesn't take packages from that repo.
    (
      { config, lib, ... }:
      {
        nixpkgs.overlays = lib.mkIf config.security.apparmor.enable (
          lib.optional (aa ? overlays.default) aa.overlays.default
        );
      }
    )
  ]
  ++ (if aa ? nixosModules.default then [ aa.nixosModules.default ] else [ ]);
}
