{ config, lib, ... }:
let
  mode = config.pyria.nix.localBuilds;
in
{
  config = lib.mkIf config.pyria.enable (lib.mkMerge [
    {
      assertions = [
        {
          assertion = mode == "sandboxed" -> config.pyria.kernel.userNamespaces;
          message = ''
            pyria.nix.localBuilds = "sandboxed" needs user namespaces, which
            pyria.kernel.userNamespaces = false turns off for root too. use
            "none" (build elsewhere) or "unsandboxed".
          '';
        }
      ];
    }
    (lib.mkIf (mode != "sandboxed") {
      nix.settings.sandbox = lib.mkDefault false;
    })
    (lib.mkIf (mode == "unsandboxed") {
      # with no sandbox, whoever can submit a derivation runs code as a
      # nixbld user with network and read access to the whole system
      nix.settings.allowed-users = lib.mkDefault [ "root" "@wheel" ];
    })
    (lib.mkIf (mode == "none") {
      nix.settings.max-jobs = lib.mkDefault 0;
    })
  ]);
}
