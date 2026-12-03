{ config, lib, pkgs, ... }:
# what easy anti-cheat linux v2 and epic's linux launcher do in userspace, and
# what a nixos system needs for it. observed on fortnite's linux beta
# (2026-12-02):
#
# - the launcher is an appimage. it downloads GE-Proton from github and runs
#   the game with it directly on the host: no steam, no pressure-vessel
#   container, so proton's binaries load host libraries from fhs paths.
# - on first launch eac's installer escapes proton's no_new_privs via
#   `systemd-run --user`, asks for root through pkexec, and installs a
#   closed-source root service (easyanticheat_eos) plus socket units, either
#   as a systemd-sysext image in /var/lib/extensions (on a read-only /usr) or
#   straight into /usr.
# - while the game runs that service loads seven bpf programs: six lsm hooks
#   that shield the game and itself (even from root) and one tracepoint that
#   logs every exec on the whole system. all unload when the game exits.
let
  cfg = config.pyria.kernel;

  # sonames GE-Proton's own elf files need and don't bundle (readelf over
  # GE-Proton11-14), plus what wine dlopens at runtime (fonts, vulkan, the
  # rest of x11, sdl, dbus). steam's fhs library list is much shorter because
  # pressure-vessel supplies everything else, which doesn't apply here.
  protonLibraries =
    p: with p; [
      stdenv.cc.cc # libstdc++, libgcc_s
      alsa-lib
      blas
      lapack
      brotli
      libdrm
      libgbm
      glib
      libGL
      gnutls
      krb5
      nghttp2
      pcsclite
      pipewire
      libpsl
      libpulseaudio
      sqlite
      udev
      libusb1
      libva
      libvdpau
      wayland
      libx11
      libxext
      libxfixes
      libxrandr
      libxcursor
      libxi
      libxinerama
      libxcomposite
      libxrender
      libxxf86vm
      libxkbcommon
      zlib
      freetype
      fontconfig
      vulkan-loader
      SDL2
      dbus
      libunwind
      libcap
      libxcrypt
    ];

  # nixos' nix-ld module is 64-bit only. GE-Proton still ships 32-bit unix
  # libraries (wine's i386 side), so set up the i686 loader the same way:
  # nix-ld reads NIX_LD_i686_linux / NIX_LD_LIBRARY_PATH_i686_linux.
  p32 = pkgs.pkgsi686Linux;
  libs32 = pkgs.buildEnv {
    name = "nix-ld-i686-libraries";
    pathsToLink = [ "/lib" ];
    paths = map lib.getLib (protonLibraries p32);
    extraPrefix = "/share/nix-ld32";
    ignoreCollisions = true;
    postBuild = ''
      ln -s ${p32.stdenv.cc.bintools.dynamicLinker} $out/share/nix-ld32/lib/ld.so
    '';
  };
  sw32 = "/run/current-system/sw/share/nix-ld32/lib";
in
{
  config = lib.mkIf (cfg.enable && cfg.eacCompat) {
    # epic's launcher readiness check names this one (KexecEnabled), and the
    # fix it documents is the cmdline form: disabled before userspace starts,
    # not only once systemd-sysctl runs.
    boot.kernelParams = [ "sysctl.kernel.kexec_load_disabled=1" ];

    # eac's installer gets root through pkexec. pyria otherwise keeps the
    # setuid pkexec wrapper off (pwnkit); a configuration that exists to run
    # eac gets it back.
    security.polkit.enable = true;
    security.polkit.enablePkexecWrapper = lib.mkForce true;

    # nixos ships systemd-sysext but no unit for it, so an eac sysext image
    # would be merged once by the installer and gone after the next boot
    # (and the launcher would ask for root again). merge it at every boot.
    systemd.additionalUpstreamSystemUnits = [ "systemd-sysext.service" ];

    # outside proton, nixos' /usr is writable, so eac takes the traditional
    # install path: the binary into /usr/local/bin, units into
    # /usr/lib/systemd/system (which systemd searches on nixos too). it only
    # creates the leaf directories (sockets.target.d) and expects these fhs
    # parents to exist; without them it fails with "installation failed with
    # 4". on a root that's wiped at boot, persist both plus
    # /var/lib/easyanticheat_eos, or eac reinstalls (and asks for root) on
    # every boot.
    systemd.tmpfiles.rules = [
      "d /usr/lib/systemd/system 0755 root root -"
      "d /usr/local/bin 0755 root root -"
    ];
    systemd.services.systemd-sysext.wantedBy = [ "sysinit.target" ];

    # the launcher appimage, GE-Proton and the easyanticheat_eos service are
    # all plain fhs binaries. 64-bit nix-ld falls back to its compiled-in
    # /run/current-system path, so the root service needs no environment.
    programs.appimage = {
      enable = true;
      binfmt = true;
    };
    programs.nix-ld = {
      enable = true;
      libraries = protonLibraries pkgs;
    };
    environment.ldso32 = "${p32.nix-ld}/libexec/nix-ld";
    environment.systemPackages = [ libs32 ];
    environment.pathsToLink = [ "/share/nix-ld32" ];
    environment.sessionVariables = {
      NIX_LD_i686_linux = "${sw32}/ld.so";
      NIX_LD_LIBRARY_PATH_i686_linux = sw32;
    };

    assertions = [
      {
        assertion = !config.pyria.security.noSetuidWrappers;
        message = ''
          pyria.kernel.eacCompat conflicts with pyria.security.noSetuidWrappers:
          eac's installer needs pkexec, and the launcher appimage mounts
          itself with fusermount3.
        '';
      }
    ];
  };
}
