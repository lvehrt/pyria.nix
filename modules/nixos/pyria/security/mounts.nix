{ config, lib, pkgs, ... }:
let
  cfg = config.pyria.security;
  procGid = toString config.ids.gids.proc;
  mount = "${pkgs.util-linux}/bin/mount";

  # /proc and /dev/shm are mounted long before any configuration is read, so
  # the options are applied by remounting. this is a unit and not an fstab
  # entry on purpose: fstab would work on a normal boot (systemd-remount-fs),
  # but it is replaced wholesale in vm variants and tests, and a unit also
  # takes effect on `switch` and undoes itself when the option is turned off.
  remount = description: apply: undo: {
    inherit description;
    wantedBy = [ "sysinit.target" ];
    after = [ "systemd-remount-fs.service" ];
    before = [
      "sysinit.target"
      "shutdown.target"
    ];
    conflicts = [ "shutdown.target" ];
    unitConfig.DefaultDependencies = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${mount} -o remount,${apply}";
      ExecStop = "${mount} -o remount,${undo}";
    };
  };
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.hidepid {
      users.groups.proc.gid = lib.mkDefault config.ids.gids.proc;
      systemd.services = lib.mkMerge [
        {
          pyria-hidepid =
            remount "Hide other users' processes in /proc" "hidepid=invisible,gid=${procGid} /proc"
              "hidepid=off,gid=0 /proc";
          # the daemons that have to see other users' processes: logind
          # tracks sessions, polkit looks up the caller of every request,
          # rtkit reads the threads it's asked to prioritise.
          systemd-logind.serviceConfig.SupplementaryGroups = [ "proc" ];
        }
        (lib.mkIf config.security.polkit.enable {
          polkit.serviceConfig.SupplementaryGroups = [ "proc" ];
        })
        (lib.mkIf config.security.rtkit.enable {
          rtkit-daemon.serviceConfig.SupplementaryGroups = [ "proc" ];
        })
      ];
    })
    (lib.mkIf cfg.noexec.shm {
      systemd.services.pyria-noexec-shm = remount "Mount /dev/shm noexec" "noexec /dev/shm" "exec /dev/shm";
    })
    (lib.mkIf cfg.noexec.tmp {
      # boot.tmp.useTmpfs builds this same unit with a fixed option string, so
      # there's nowhere to add noexec; pyria defines the mount itself instead.
      assertions = [
        {
          assertion = !config.boot.tmp.useTmpfs;
          message = ''
            pyria.security.noexec.tmp mounts its own tmpfs on /tmp; turn
            boot.tmp.useTmpfs off (boot.tmp.tmpfsSize is still honoured).
          '';
        }
      ];
      systemd.mounts = [
        {
          what = "tmpfs";
          where = "/tmp";
          type = "tmpfs";
          wantedBy = [ "local-fs.target" ];
          mountConfig.Options = lib.concatStringsSep "," [
            "mode=1777"
            "strictatime"
            "rw"
            "nosuid"
            "nodev"
            "noexec"
            "size=${toString config.boot.tmp.tmpfsSize}"
          ];
        }
      ];
    })
  ];
}
