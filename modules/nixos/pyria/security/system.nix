{ config, lib, ... }:
{
  config = lib.mkIf config.pyria.security.enable {
    # the boot menu editor lets anyone at the keyboard append
    # init=/bin/sh to the kernel command line. only matters with systemd-boot
    # (lanzaboote ignores it and its signed images can't be edited anyway).
    boot.loader.systemd-boot.editor = lib.mkDefault false;

    # no root shell in the initrd when stage 1 fails. the cost: a broken
    # boot needs a rescue usb instead of the emergency prompt.
    boot.initrd.systemd.emergencyAccess = lib.mkDefault false;

    # the setuid pkexec wrapper (cve-2021-4034 "pwnkit" lived here) is
    # opt-in since 26.11; keep it off even if something else enables polkit
    security.polkit.enablePkexecWrapper = lib.mkDefault false;

    # ENCRYPT_METHOD already defaults to YESCRYPT and UMASK to 077 in
    # nixpkgs; raise the yescrypt cost (1-11, upstream default 5). each step
    # roughly doubles hashing time, so this mostly slows offline cracking of
    # a stolen /etc/shadow. only affects passwords set with passwd/chpasswd,
    # not users.users.*.hashedPassword.
    security.loginDefs.settings.YESCRYPT_COST_FACTOR = lib.mkDefault 8;
  };
}
