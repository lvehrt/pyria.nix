{ config, lib, ... }:
let
  hardened = lib.filterAttrs (_: v: v.harden) config.pyria.services;
  # a reasonable floor for a network daemon. all mkDefault: the service's
  # own module (normal priority) wins wherever it disagrees.
  # the two that most often need loosening:
  # - ProtectSystem = "strict" makes everything read-only except the unit's
  #   StateDirectory/RuntimeDirectory/ReadWritePaths
  # - MemoryDenyWriteExecute breaks anything with a jit (node, java, .net,
  #   luajit, some media transcoders)
  baseline = lib.mapAttrs (_: lib.mkDefault) {
    NoNewPrivileges = true;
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

  # naming a service that doesn't exist would silently create an empty unit
  assertions = lib.mapAttrsToList (
    name: _:
    let
      svc = config.systemd.services.${name};
    in
    {
      assertion = svc.script != "" || svc.serviceConfig ? ExecStart;
      message = "pyria.services.${name}.harden: there's no systemd service called ${name} (no ExecStart or script).";
    }
  ) hardened;
}
