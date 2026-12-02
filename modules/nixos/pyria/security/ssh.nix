{ config, lib, ... }:
{
  # only settings; services.openssh.enable is left alone, so this is inert on
  # a machine without sshd. root login stays at the nixpkgs default
  # (prohibit-password): deploy tools log in as root with a key, and turning
  # that off from here would lock them out.
  config = lib.mkIf config.pyria.security.ssh.harden {
    services.openssh.settings = {
      # passwords get guessed and phished; keys don't
      PasswordAuthentication = lib.mkDefault false;
      KbdInteractiveAuthentication = lib.mkDefault false;
      # per connection, before sshd's per-source penalties take over
      MaxAuthTries = lib.mkDefault 3;
      # seconds an unauthenticated connection may sit open
      LoginGraceTime = lib.mkDefault 30;
    };
  };
}
