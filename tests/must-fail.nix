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
