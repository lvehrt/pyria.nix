# one attrset per configuration the matrix builds; the vm tests reuse
# defaults, fortress and eac
{
  defaults = { };
  fortress = {
    pyria.kernel.config = "fortress";
  };
  eac = {
    pyria.kernel.eacCompat = true;
  };
  fortress-eac = {
    pyria.kernel.config = "fortress";
    pyria.kernel.eacCompat = true;
  };
  boot = {
    pyria.boot.enable = true;
    pyria.boot.luks.enable = true;
  };
  optins = {
    pyria.kernel.disableIa32 = true;
    pyria.security.lockKernelModules = true;
    pyria.security.noSetuidWrappers = true;
    pyria.security.usbguard = true;
    pyria.security.immutableEtc = true;
    pyria.security.swap.zram = true;
    pyria.security.escalation = "run0";
    pyria.services.chronyd.harden = true;
    pyria.services.chronyd.maxExposure = 3.5;
  };
  run0-shim = {
    pyria.security.escalation = "run0";
    pyria.security.sudoShim.enable = true;
  };
  dbus-mediation = {
    pyria.security.apparmor.dbusMediation = true;
  };
  fortress-nobuild = {
    pyria.kernel.config = "fortress";
    pyria.nix.localBuilds = "none";
  };
}
