{ config, lib, pkgs, ... }:
let
  hardened = lib.filterAttrs (_: v: v.harden) config.pyria.services;
  capped = lib.filterAttrs (_: v: v.maxExposure != null) config.pyria.services;
  # systemd-analyze's --threshold is the exposure score times ten. even
  # offline it starts a test manager that insists on creating /run/systemd,
  # which the nix build sandbox doesn't have, so it runs in a bwrap root
  # with a tmpfs /run (bwrap needs user namespaces on the build machine).
  exposureCheck =
    name: max:
    pkgs.runCommand "pyria-exposure-${name}"
      {
        nativeBuildInputs = [
          config.systemd.package
          pkgs.bubblewrap
        ];
      }
      ''
        unit=${config.systemd.units."${name}.service".unit}/${name}.service
        if ! bwrap --ro-bind /nix /nix --tmpfs /run --tmpfs /tmp --proc /proc --dev /dev \
            systemd-analyze security --offline=true \
            --threshold=${toString (builtins.ceil (max * 10))} "$unit" > report; then
          cat report
          echo "pyria: ${name}.service is more exposed than pyria.services.${name}.maxExposure = ${toString max}" >&2
          exit 1
        fi
        mv report $out
      '';
  # a reasonable floor for a network daemon. all mkDefault: the service's
  # own module (normal priority) wins wherever it disagrees.
  # the two that most often need loosening:
  # - ProtectSystem = "strict" makes everything read-only except the unit's
  #   StateDirectory/RuntimeDirectory/ReadWritePaths
  # - MemoryDenyWriteExecute breaks anything with a jit (node, java, .net,
  #   luajit, some media transcoders)
  # - CapabilityBoundingSet = "" drops every capability, including
  #   CAP_NET_BIND_SERVICE: a daemon on a port below 1024 needs that one back
  # - ProcSubset = "pid" hides /proc/cpuinfo, /proc/meminfo and friends, which
  #   some runtimes read at startup
  baseline = lib.mapAttrs (_: lib.mkDefault) {
    NoNewPrivileges = true;
    CapabilityBoundingSet = "";
    AmbientCapabilities = "";
    ProcSubset = "pid";
    RemoveIPC = true;
    PrivateTmp = true;
    PrivateDevices = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectKernelLogs = true;
    ProtectControlGroups = true;
    ProtectClock = true;
    ProtectHostname = true;
    ProtectProc = "invisible";
    RestrictSUIDSGID = true;
    RestrictRealtime = true;
    RestrictNamespaces = true;
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    SystemCallArchitectures = "native";
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
      "~@resources"
    ];
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
    ];
    UMask = "0077";
  };
in
{
  systemd.services = lib.mapAttrs (_: _: { serviceConfig = baseline; }) hardened;
  system.checks = lib.mapAttrsToList (name: v: exposureCheck name v.maxExposure) capped;

  # naming a service that doesn't exist would silently create an empty unit
  assertions = lib.mapAttrsToList (
    name: _:
    let
      # harden defines a (then empty) unit of that name; maxExposure alone
      # doesn't, so the lookup needs a fallback to get as far as the message
      svc =
        config.systemd.services.${name} or {
          script = "";
          serviceConfig = { };
        };
    in
    {
      assertion = svc.script != "" || svc.serviceConfig ? ExecStart;
      message = "pyria.services.${name}: there's no systemd service called ${name} (no ExecStart or script).";
    }
  ) (hardened // capped);
}
