{ ... }:
{
  # this used to set security.ima.enable, which isn't a nixos option, and it
  # (and audit.nix) were never imported, so neither ever took effect.
  imports = [
    ./network.nix
    ./apparmor.nix
    ./allocator.nix
    ./audit.nix
    ./appliance.nix
    ./system.nix
    ./escalation.nix
    ./time.nix
    ./swap.nix
    ./services.nix
    ./nix.nix
    ./mounts.nix
    ./ssh.nix
  ];
}
