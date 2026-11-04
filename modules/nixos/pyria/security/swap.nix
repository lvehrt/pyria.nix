{ config, lib, ... }:
let
  cfg = config.pyria.security.swap;
  # swapDevices is a list the user owns, so pyria can't mkDefault
  # randomEncryption into it without redefining their entries; it warns
  # instead. a swap file or partition inside an encrypted root shows up as a
  # plain path, so only flag what's clearly a raw partition.
  plainSwap = lib.filter (
    s:
    !s.randomEncryption.enable
    && !(lib.hasPrefix "/dev/mapper/" s.device)
    && lib.hasPrefix "/dev/" s.device
  ) config.swapDevices;
in
{
  config = lib.mkMerge [
    (lib.mkIf (cfg.warnUnencrypted && plainSwap != [ ]) {
      warnings = [
        ''
          pyria: swap on ${lib.concatMapStringsSep ", " (s: s.device) plainSwap} is unencrypted.
          set randomEncryption.enable = true on it (this loses hibernation,
          which pyria.kernel already blocks via lockdown/protectKernelImage),
          put it inside luks, or use pyria.security.swap.zram.
        ''
      ];
    })
    (lib.mkIf cfg.zram {
      zramSwap.enable = true;
    })
  ];
}
