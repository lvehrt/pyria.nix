{ config, lib, ... }:
let
  cfg = config.pyria.security.audit;
  atLeast = l: lib.elem cfg.level (
    {
      minimal = [ "minimal" "standard" "verbose" ];
      standard = [ "standard" "verbose" ];
      verbose = [ "verbose" ];
    }.${l}
  );
  # without ia32_emulation=0 a process can enter the kernel through the
  # 32-bit syscall table, which arch=b64 rules don't see
  archs = [ "b64" ] ++ lib.optional (!config.pyria.kernel.disableIa32) "b32";
  forArchs = f: map f archs;
  # a real login (auid set) acting as or becoming root
  byUser = "-F auid>=1000 -F auid!=unset";

  minimal = [
    "-w /etc/passwd -p wa -k identity"
    "-w /etc/shadow -p wa -k identity"
    "-w /etc/group -p wa -k identity"
    "-w /etc/gshadow -p wa -k identity"
    "-w /etc/sudoers -p wa -k sudoers"
    # module loads, by syscall: on nixos insmod/modprobe/rmmod live in the
    # store, so path watches on /sbin/* match nothing
    "-a always,exit -F arch=b64 -S kexec_load,kexec_file_load -k kexec"
    # setting the clock outright. adjtimex/clock_adjtime are what chrony
    # calls every few seconds, so those only count when a user does it
    "-a always,exit -F arch=b64 -S settimeofday,clock_settime -k time"
  ]
  ++ forArchs (a: "-a always,exit -F arch=${a} -S init_module,finit_module,delete_module -k modules");

  standard =
    forArchs (a: "-a always,exit -F arch=${a} -S execve,execveat -F euid=0 ${byUser} -k root-exec")
    ++ [
      "-a always,exit -F arch=b64 -S setuid,setgid,setreuid,setregid,setresuid,setresgid ${byUser} -k id-change"
      "-a always,exit -F arch=b64 -S capset ${byUser} -k id-change"
      "-a always,exit -F arch=b64 -S adjtimex,clock_adjtime ${byUser} -k time"
      "-w /root/.ssh -p wa -k root-ssh"
    ];

  verbose =
    forArchs (a: "-a always,exit -F arch=${a} -S execve,execveat -k exec")
    ++ [ "-a always,exit -F arch=b64 -S socket -k socket" ];
in
{
  config = lib.mkIf cfg.enable {
    security.audit.enable = true;
    # auditd keeps the trail in /var/log/audit instead of only the journal
    security.auditd.enable = true;
    security.audit.rules =
      minimal
      ++ lib.optionals (atLeast "standard") standard
      ++ lib.optionals (atLeast "verbose") verbose
      ++ cfg.extraRules;
  };
}
