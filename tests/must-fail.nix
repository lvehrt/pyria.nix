# configurations that must be refused by an assertion; run.sh checks each
# one fails to evaluate with "Failed assertions"
{
  eac-ia32 = {
    pyria.kernel.eacCompat = true;
    pyria.kernel.disableIa32 = true;
  };
  eac-no-userns = {
    pyria.kernel.eacCompat = true;
    pyria.kernel.userNamespaces = false;
  };
  eac-allocator = {
    pyria.kernel.eacCompat = true;
    pyria.security.allocator.enable = true;
  };
  # fedora's kernel only takes fedora-signed modules
  eac-extra-modules =
    { pkgs, ... }:
    {
      pyria.kernel.eacCompat = true;
      boot.extraModulePackages = [ pkgs.hello ];
    };
  # eac's installer needs pkexec, the launcher appimage fusermount3
  eac-no-setuid = {
    pyria.kernel.eacCompat = true;
    pyria.security.noSetuidWrappers = true;
  };
  eac-nvidia = {
    pyria.kernel.eacCompat = true;
    services.xserver.videoDrivers = [ "nvidia" ];
    # nixpkgs' nvidia module errors at eval without it, before any assertion
    hardware.nvidia.open = false;
  };
  # fedora's kernel has no apparmor to enable
  eac-apparmor = {
    pyria.kernel.eacCompat = true;
    security.apparmor.enable = true;
  };
  eac-no-bpf-lsm =
    { lib, ... }:
    {
      pyria.kernel.eacCompat = true;
      security.lsm = lib.mkForce [ "landlock" "yama" ];
    };
  boot-eac-no-secureboot = {
    pyria.boot.enable = true;
    pyria.boot.secureboot.enable = false;
    pyria.boot.eac.enable = true;
  };
  boot-eac-initrd-secrets = {
    pyria.boot.enable = true;
    pyria.boot.eac.enable = true;
    specialisation.eac.configuration.boot.initrd.secrets."/etc/key" = null;
  };
  shim-without-run0 = {
    pyria.security.sudoShim.enable = true;
  };
  dbus-mediation-no-setuid = {
    pyria.security.apparmor.dbusMediation = true;
    pyria.security.noSetuidWrappers = true;
  };
  hybrid-luks = {
    pyria.boot.enable = true;
    pyria.boot.luks.enable = true;
    pyria.boot.luks.mode = "hybrid";
  };
  exposure-missing-service = {
    pyria.services.no-such-service.maxExposure = 5;
  };
  exempt-no-userns =
    { pkgs, ... }:
    {
      pyria.kernel.config = "fortress";
      pyria.nix.localBuilds = "unsandboxed";
      pyria.security.allocator.exempt = [ pkgs.hello ];
    };
  noexec-tmp-twice = {
    pyria.security.noexec.tmp = true;
    boot.tmp.useTmpfs = true;
  };
  fortress-sandboxed = {
    pyria.kernel.config = "fortress";
    pyria.nix.localBuilds = "sandboxed";
  };
}
