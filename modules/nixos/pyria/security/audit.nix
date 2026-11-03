{ config, lib, ... }:
let
  cfg = config.pyria.security.audit;
in
{
  config = lib.mkIf cfg.enable {
    security.audit.enable = true;
    # auditd keeps the trail in /var/log/audit instead of only the journal
    security.auditd.enable = true;
    security.audit.rules = [
      "-a always,exit -F arch=b64 -S execve"
      "-w /etc/passwd -p wa"
      "-w /etc/shadow -p wa"
      # module loads, by syscall: on nixos insmod/modprobe/rmmod live in the
      # store, so the old /sbin/* path watches matched nothing (and auditctl
      # errors on watches whose parent dir doesn't exist)
      "-a always,exit -F arch=b64 -S init_module,finit_module,delete_module"
      "-w /etc/sudoers -p wa"
      "-w /root/.ssh -p wa"
      "-a always,exit -F arch=b64 -S setuid -S setgid"
      "-a always,exit -F arch=b64 -S capset"
      "-a always,exit -F arch=b64 -S socket"
    ] ++ cfg.extraRules;
  };
}
