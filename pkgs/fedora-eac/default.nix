# fedora's signed shim, grub and kernel, unpacked and otherwise untouched.
#
# easy anti-cheat linux v2 only runs when the boot chain of the current
# session was verified by a well-known key (fedora's secure boot ca, the
# microsoft uefi ca for shim, ...), and the kernel and every module are signed
# by one too. a nixpkgs kernel can't be that, so pyria.kernel.eacCompat boots
# these instead. every binary here keeps the signature fedora's build put on
# it: nothing may modify vmlinuz, shim, grub or a .ko (no stripping, no
# rebuildImage, no patching), or the chain stops being fedora's.
#
# sources.json and kernel.config are bumped together by ./update.sh.
{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  rpm,
  cpio,
  kmod,
  sbsigntool,
  linuxPackagesFor,
}:
let
  sources = lib.importJSON ./sources.json;
  inherit (sources.kernel) version release;
  modDirVersion = "${version}-${release}.x86_64";

  rpmFile = name: fetchurl { inherit (sources.rpms.${name}) url hash; };
  unpackRpms = lib.concatMapStrings (n: ''
    rpm2cpio ${rpmFile n} | cpio -idm --quiet --no-absolute-filenames
  '');

  # the committed copy of the rpm's /lib/modules/<ver>/config. reading a file
  # from the repo is not import-from-derivation, and nixos needs the config at
  # eval time (system.requiredKernelConfig, our own assertions). the build
  # below refuses to finish if it doesn't match the rpm.
  configFile = ./kernel.config;
  configAttrs = lib.listToAttrs (
    lib.concatMap (
      line:
      let
        set = builtins.match "(CONFIG_[A-Za-z0-9_]+)=(.*)" line;
        unset = builtins.match "# (CONFIG_[A-Za-z0-9_]+) is not set" line;
      in
      if set != null then
        [ (lib.nameValuePair (lib.elemAt set 0) (lib.elemAt set 1)) ]
      else if unset != null then
        [ (lib.nameValuePair (lib.elemAt unset 0) "n") ]
      else
        [ ]
    ) (lib.splitString "\n" (builtins.readFile configFile))
  );
  # same interface as nixpkgs kernels' passthru.config (kernel/build.nix)
  kernelConfig =
    let
      name = attr: "CONFIG_" + attr;
      self = {
        isSet = attr: configAttrs ? ${name attr};
        getValue = attr: configAttrs.${name attr} or null;
        isYes = attr: self.getValue attr == "y";
        isNo = attr: self.getValue attr == "n";
        isModule = attr: self.getValue attr == "m";
        isEnabled = attr: self.isModule attr || self.isYes attr;
        isDisabled = attr: !(self.isSet attr) || self.isNo attr;
      };
    in
    self // configAttrs;

  baseFeatures = {
    ia32Emulation = kernelConfig.isYes "IA32_EMULATION";
    efiBootStub = kernelConfig.isYes "EFI_STUB";
    netfilterRPFilter = kernelConfig.isEnabled "IP_NF_MATCH_RPFILTER";
  };

  # overridable because boot.kernelPackages' apply calls
  # kernel.override (args: { features, kernelPatches, randstructSeed })
  mkKernel = lib.makeOverridable (
    {
      features ? { },
      kernelPatches ? [ ],
      randstructSeed ? "",
    }:
    if kernelPatches != [ ] then
      throw ''
        pyria: boot.kernelPatches can't apply to fedora's prebuilt, signed
        kernel (pyria.kernel.eacCompat). drop them for this configuration.
      ''
    else if randstructSeed != "" then
      throw ''
        pyria: boot.kernel.randstructSeed can't apply to fedora's prebuilt
        kernel (pyria.kernel.eacCompat).
      ''
    else
      stdenvNoCC.mkDerivation {
        pname = "linux-fedora";
        inherit version;

        dontUnpack = true;
        # no strip, no patchelf, no recompression: signatures must survive
        dontFixup = true;
        nativeBuildInputs = [
          rpm
          cpio
          kmod
        ];

        installPhase = ''
          runHook preInstall
          mkdir root && cd root
          ${unpackRpms [
            "kernel-core"
            "kernel-modules-core"
            "kernel-modules"
            "kernel-modules-extra"
          ]}
          m=lib/modules/${modDirVersion}
          if ! cmp -s "$m/config" ${configFile}; then
            echo "pkgs/fedora-eac/kernel.config doesn't match the pinned rpm; run pkgs/fedora-eac/update.sh" >&2
            exit 1
          fi
          mkdir -p $out/lib/modules
          mv "$m/vmlinuz" $out/bzImage
          mv "$m/System.map" $out/System.map
          # build/source point into /usr/src (kernel-devel), which we never ship
          rm -f "$m/.vmlinuz.hmac" "$m/build" "$m/source"
          mv "$m" $out/lib/modules/
          # fedora's rpms leave modules.dep & co to depmod in %post. depmod
          # only writes those index files; the .ko files stay as signed.
          depmod -b $out -a ${modDirVersion}
          runHook postInstall
        '';

        passthru = {
          inherit modDirVersion stdenv;
          config = kernelConfig;
          features = lib.recursiveUpdate baseFeatures features;
          target = "bzImage";
          baseVersion = version;
          kernelOlder = lib.versionOlder version;
          kernelAtLeast = lib.versionAtLeast version;
          isZen = false;
          isLTS = false;
          withRust = kernelConfig.isYes "RUST";
          isModular = true;
          buildDTBs = false;
          configfile = configFile;
          commonMakeFlags = [ ];
          # read by kernel/module-certs.nix: never rebuildImage this one
          signedPrebuilt = true;
          fedoraRelease = sources.fedora;
        };

        meta = {
          description = "Fedora ${sources.fedora}'s signed kernel ${version}-${release}, unmodified";
          license = lib.licenses.gpl2Only;
          platforms = [ "x86_64-linux" ];
          sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
        };
      }
  ) { };

  # shimx64.efi (microsoft uefi ca, carries fedora's ca), mmx64.efi
  # (MokManager, which shim falls back to), grubx64.efi (fedora's key; its
  # prefix is /EFI/fedora, so it must live there on the esp)
  efi = stdenvNoCC.mkDerivation {
    pname = "fedora-shim-grub";
    version = sources.fedora;
    dontUnpack = true;
    dontFixup = true;
    nativeBuildInputs = [
      rpm
      cpio
      sbsigntool
    ];
    installPhase = ''
      runHook preInstall
      mkdir root && cd root
      ${unpackRpms [
        "shim-x64"
        "grub2-efi-x64"
      ]}
      mkdir -p $out/EFI/fedora
      for f in usr/lib/efi/shim/*/EFI/fedora/shimx64.efi \
               usr/lib/efi/shim/*/EFI/fedora/mmx64.efi \
               usr/lib/efi/grub2/*/EFI/fedora/grubx64.efi; do
        # sanity: each one still carries an authenticode signature
        sbverify --list "$f" | grep -q 'signature 1'
        install -m0644 "$f" $out/EFI/fedora/
      done
      runHook postInstall
    '';
    meta = {
      description = "Fedora ${sources.fedora}'s signed shim and grub, unmodified";
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
in
{
  kernel = mkKernel;
  kernelPackages = linuxPackagesFor mkKernel;
  inherit efi sources;
}
