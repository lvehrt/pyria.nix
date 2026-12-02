# wrap a package so everything it starts runs on the libc allocator instead
# of the system-wide hardened_malloc preload.
#
#   exempt = import ./exempt-allocator.nix { inherit pkgs; };
#   exempt pkgs.chromium
#
# nixos preloads the allocator through /etc/ld-nix.so.preload, which the
# dynamic loader reads in every process; there's no per-program switch. the
# launcher starts the program in a mount namespace where that file is empty.
# nothing else about the namespace differs from the host (/ is bound as is).
# on a system without the preload the launcher just execs the program.
#
# costs: bubblewrap needs user namespaces, and the program runs with
# no_new_privs, so setuid helpers (sudo, pkexec) don't work from inside it.
{ pkgs }:
let
  inherit (pkgs) lib;

  launch = pkgs.writeShellScript "pyria-libc-malloc-launch" ''
    target="$1"
    shift
    if preload="$(${pkgs.coreutils}/bin/readlink -f /etc/ld-nix.so.preload 2>/dev/null)" \
       && [ -s "$preload" ]; then
      exec ${pkgs.bubblewrap}/bin/bwrap \
        --dev-bind / / \
        --ro-bind ${pkgs.emptyFile} "$preload" \
        --die-with-parent \
        -- "$target" "$@"
    fi

    exec "$target" "$@"
  '';
in
pkg:
pkgs.runCommand "${lib.getName pkg}-libc-malloc"
  {
    nativeBuildInputs = [ pkgs.makeWrapper ];
    meta = pkg.meta or { };
    passthru = (pkg.passthru or { }) // {
      unwrapped = pkg;
    };
  }
  ''
    mkdir -p "$out/bin"

    # link the package through, holding back the two trees that get rewritten
    for d in ${pkg}/*; do
      [ -e "$d" ] || continue
      case "$(basename "$d")" in
        bin|share) ;;
        *) ln -s "$d" "$out/$(basename "$d")" ;;
      esac
    done

    if [ -d ${pkg}/share ]; then
      mkdir -p "$out/share"
      for d in ${pkg}/share/*; do
        [ -e "$d" ] || continue
        case "$(basename "$d")" in
          applications) ;;
          *) ln -s "$d" "$out/share/$(basename "$d")" ;;
        esac
      done
    fi

    for f in ${pkg}/bin/*; do
      [ -e "$f" ] || continue
      makeWrapper ${launch} "$out/bin/$(basename "$f")" --add-flags "$f"
    done

    # .desktop files often carry an absolute ''${pkg}/bin/... path, so a
    # program started from a launcher would skip the wrapper and keep the
    # hardened allocator. copy them and point them at $out/bin. entries with
    # a bare `Exec=foo` resolve through PATH and already reach the wrapper.
    if [ -d ${pkg}/share/applications ]; then
      mkdir -p "$out/share/applications"
      cp -rL ${pkg}/share/applications/. "$out/share/applications/"
      chmod -R u+w "$out/share/applications"
      find "$out/share/applications" -type f \
        -exec sed -i "s|${pkg}/bin/|$out/bin/|g" {} +
    fi
  ''
