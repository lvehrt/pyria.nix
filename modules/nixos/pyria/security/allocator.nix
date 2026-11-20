{ lib, config, pkgs, ... }:
let
  hardened = lib.hasPrefix "graphene-hardened" config.environment.memoryAllocator.provider;
  links = pkg: builtins.elem "-Dmimalloc=enabled" (pkg.nix-cli.mesonFlags or [ ]);
in
{
  config = lib.mkMerge [
    {
      environment.memoryAllocator.provider =
        lib.mkIf config.pyria.security.allocator.enable (lib.mkDefault "graphene-hardened");
    }
    # nix >= 2.35 links mimalloc as its malloc; next to the hardened_malloc preload, memory crosses
    # allocators and hardened_malloc aborts ("invalid free") in every download, nix-daemon included
    (lib.mkIf hardened {
      nix.package = lib.mkIf (links pkgs.nix) (lib.mkDefault (pkgs.nix.overrideScope (_: prev: {
        nix-cli = prev.nix-cli.override { withMimalloc = false; };
      })));
      assertions = [
        {
          assertion = !(links config.nix.package);
          message = ''
            nix.package links mimalloc, which aborts under the hardened_malloc
            preload ("fatal allocator error: invalid free"). nix-daemon crashes
            on every substitution, so the system can't rebuild itself. build it
            without:
              nix.package = <package>.overrideScope (_: prev: {
                nix-cli = prev.nix-cli.override { withMimalloc = false; };
              });
          '';
        }
      ];
    })
  ];
}
