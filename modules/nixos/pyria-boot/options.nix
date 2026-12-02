{ lib, config, ... }:
{
  options.pyria.boot = {
    # deliberately NOT defaulted to config.pyria.enable: boot changes can
    # brick a machine, so boot hardening is opt-in even when pyria is on.
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Enable Pyria's boot hardening (secure boot, hybrid LUKS unlock)";
    };
    secureboot = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = config.pyria.boot.enable;
        example = true;
        description = "Enable UEFI secure boot with your own keys, via lanzaboote";
      };
      pkiBundle = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/sbctl";
        example = "/persist/secureboot";
        description = ''
          Directory holding the sbctl PKI bundle (secure boot keys).
          On impermanence setups, point this at persistent storage.
        '';
      };
      efiSysMountPoint = lib.mkOption {
        type = lib.types.str;
        default = "/boot";
        description = "Mount point of the EFI system partition";
      };
    };
    eac = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Add an "eac" specialisation with pyria.kernel.eacCompat and a boot
          entry that runs it through Fedora's signed shim -> grub -> kernel,
          which Easy Anti-Cheat Linux v2 accepts. The lanzaboote entries keep
          your own keys; boot "Pyria EAC" (or run `pyria-reboot-eac`) only to
          play protected games.

          Needs the Microsoft UEFI CA in db (`sbctl enroll-keys --microsoft`)
          for shim to load, and **no Machine Owner Keys**: EAC v2 requires
          every enrolled MOK to be well-known, whichever entry you boot.
        '';
      };
      configurationLimit = lib.mkOption {
        type = lib.types.ints.positive;
        default = 3;
        description = ''
          How many generations get an EAC entry. Each copies a ~18MB kernel
          and its initrd to the ESP.
        '';
      };
      efiBootEntry = lib.mkOption {
        type = lib.types.bool;
        default = config.boot.loader.efi.canTouchEfiVariables;
        defaultText = lib.literalExpression "config.boot.loader.efi.canTouchEfiVariables";
        description = ''
          Create a "Pyria EAC" firmware boot entry pointing at shim, if there
          isn't one. It's never added to BootOrder. Booting it from
          systemd-boot instead wouldn't help: then your own key would be
          verifying a step of the chain.
        '';
      };
    };
    luks = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = "Let Pyria manage unlocking of the root LUKS2 device";
      };
      mode = lib.mkOption {
        type = lib.types.enum [ "standard" "hybrid" ];
        default = "standard";
        description = ''
          "standard": plain systemd-initrd LUKS unlock of `device`.
          "hybrid": passphrase + hardware-backed (FIDO2/TPM2) key derivation
          with a detached header, as described in pyria.rs's
          docs/crypto/hybrid-enrollment.md.
        '';
      };
      device = lib.mkOption {
        type = lib.types.str;
        default = "/dev/disk/by-label/nixos";
        example = "/dev/disk/by-partlabel/nixos";
        description = "The encrypted device to unlock at boot";
      };
      name = lib.mkOption {
        type = lib.types.str;
        default = "nixos";
        description = "Device-mapper name the unlocked device appears as";
      };
    };
  };
}
