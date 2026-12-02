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
  # the eac specialisation next to lanzaboote, under a main configuration
  # that turns on everything the eac entry has to drop
  boot-eac = {
    pyria.boot.enable = true;
    pyria.boot.eac.enable = true;
    pyria.kernel.config = "fortress";
    pyria.nix.localBuilds = "none";
    pyria.security.allocator.enable = true;
  };
  optins = {
    pyria.kernel.disableIa32 = true;
    pyria.security.lockKernelModules = true;
    pyria.security.noSetuidWrappers = true;
    pyria.security.usbguard = true;
    pyria.security.immutableEtc = true;
    pyria.security.swap.zram = true;
    pyria.security.hidepid = true;
    pyria.security.noexec.shm = true;
    pyria.security.noexec.tmp = true;
    pyria.security.audit.immutable = true;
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
  allocator-exempt =
    { pkgs, ... }:
    {
      pyria.security.allocator.exempt = [ pkgs.hello ];
    };
  # importing pyria must not get in the way of a system's own apparmor setup
  own-apparmor = {
    pyria.security.apparmor.enable = false;
    security.apparmor.enable = true;
  };
  sshd = {
    services.openssh.enable = true;
  };
  # the opt-ins a desktop can live with, booted by the "userspace" vm test
  userspace =
    { pkgs, ... }:
    {
      pyria.security.hidepid = true;
      pyria.security.noexec.shm = true;
      pyria.security.noexec.tmp = true;
      pyria.security.audit.immutable = true;
      pyria.security.allocator.exempt = [
        # prints how many of its own mappings come from hardened_malloc
        (pkgs.writeShellScriptBin "malloc-probe" "${pkgs.gnugrep}/bin/grep -c hardened_malloc /proc/self/maps")
      ];
      services.openssh.enable = true;
      security.polkit.enable = true;
    };
  fortress-nobuild = {
    pyria.kernel.config = "fortress";
    pyria.nix.localBuilds = "none";
  };
}
