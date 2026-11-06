{
  description = "pyria eval/build matrix and nixos vm tests";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/0bb2eedc20e4739f29e8045034f2828ad7054f8f";
    pyria = {
      url = "path:..";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs =
    { nixpkgs, pyria, ... }:
    let
      lib = nixpkgs.lib;
      base = {
        fileSystems."/" = {
          device = "/dev/disk/by-label/nixos";
          fsType = "ext4";
        };
        boot.loader.systemd-boot.enable = true;
        users.users.root.hashedPassword = "!";
        users.allowNoPasswordLogin = true;
        system.stateVersion = "26.11";
        pyria.enable = true;
        nixpkgs.hostPlatform = "x86_64-linux";
      };
      mk =
        extra:
        lib.nixosSystem {
          modules = [
            pyria.nixosModules.pyria
            pyria.nixosModules.pyria-boot
            base
            extra
          ];
        };
      profiles = import ./profiles.nix;
    in
    {
      nixosConfigurations = lib.mapAttrs (_: mk) profiles;
      checks.x86_64-linux = import ./vm.nix {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        pyriaModules = [ pyria.nixosModules.pyria ];
        inherit profiles;
      };
      mustFail = lib.mapAttrs (_: mk) (import ./must-fail.nix);
      mustFailBuild = lib.mapAttrs (_: mk) (import ./must-fail-build.nix);
    };
}
