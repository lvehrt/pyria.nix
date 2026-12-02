{ config, lib, ... }:
let
  cfg = config.pyria.nix;
  mode = cfg.localBuilds;
  # anyone the daemon trusts besides root. a trusted user can import unsigned
  # store paths and override daemon settings, which is root by another name.
  trusted = lib.subtractLists [ "root" ] config.nix.settings.trusted-users;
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
      warnings = lib.optional (cfg.warnTrustedUsers && trusted != [ ]) ''
        pyria: nix.settings.trusted-users contains ${lib.concatStringsSep ", " trusted}.
        a trusted nix user is root without a password: anything running as
        them can have the daemon run code as root, so the sudo prompt and
        wheel-only escalation stop meaning anything for those accounts. keep
        the list at root and go through sudo, or set
        pyria.nix.warnTrustedUsers = false if this is deliberate (a remote
        builder's deploy user, say).
      '';
      # the daemon is a root service every local account can otherwise send
      # derivations to. with the sandbox off this is what keeps untrusted
      # users from running build code against the whole system; with it on
      # it still keeps them away from the daemon's own attack surface.
      nix.settings.allowed-users = lib.mkDefault [
        "root"
        "@wheel"
      ];
    }
    (lib.mkIf (mode != "sandboxed") {
      nix.settings.sandbox = lib.mkDefault false;
    })
    (lib.mkIf (mode == "none") {
      nix.settings.max-jobs = lib.mkDefault 0;
    })
  ]);
}
