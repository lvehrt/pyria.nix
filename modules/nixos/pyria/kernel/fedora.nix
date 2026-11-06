{ lib, config, ... }:
let
  eacCompat = config.pyria.kernel.eacCompat;
in
{
  # pull a signed fedora shim, fedora kernel, and mkForce them into existence.
  #
  # not implemented yet: the idea is that an anti-cheat attesting the boot
  # chain would recognise a distro-signed shim+kernel, which a self-signed
  # lanzaboote chain never is. open questions before this can work: whether
  # eac v2 actually attests the chain at all, booting a fedora kernel with a
  # nixos initrd (module tree, firmware, the module-certs rebuild), and
  # keeping it patched outside nixpkgs. empty on purpose until then.
  config = lib.mkIf eacCompat { };
}
