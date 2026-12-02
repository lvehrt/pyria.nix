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
  ia32 = !config.pyria.kernel.disableIa32;
  archs = [ "b64" ] ++ lib.optional ia32 "b32";
  forArchs = f: map f archs;
  # the same rule under both tables, where the 32-bit one names its syscalls
  # differently (setuid32, clock_settime64, ...). every name here was checked
  # against libaudit's i386 table: one it doesn't know fails the whole load.
  perArch =
    {
      b64,
      b32,
      tail,
    }:
    [ "-a always,exit -F arch=b64 -S ${b64} ${tail}" ]
    ++ lib.optional ia32 "-a always,exit -F arch=b32 -S ${b32} ${tail}";
  # a real login (auid set) acting as or becoming root
  byUser = "-F auid>=1000 -F auid!=unset";
  idCalls = "setuid,setgid,setreuid,setregid,setresuid,setresgid";

  minimal = [
    "-w /etc/passwd -p wa -k identity"
    "-w /etc/shadow -p wa -k identity"
    "-w /etc/group -p wa -k identity"
    "-w /etc/gshadow -p wa -k identity"
    "-w /etc/sudoers -p wa -k sudoers"
    # 64-bit only: the 32-bit table has no kexec_file_load and libaudit
    # doesn't know its kexec_load. kexec is off regardless
    # (kexec_load_disabled, lockdown); this records the attempt.
    "-a always,exit -F arch=b64 -S kexec_load,kexec_file_load -k kexec"
  ]
  # setting the clock outright. adjtimex/clock_adjtime are what chrony
  # calls every few seconds, so those only count when a user does it
  ++ perArch {
    b64 = "settimeofday,clock_settime";
    b32 = "settimeofday,clock_settime,clock_settime64,stime";
    tail = "-k time";
  }
  # module loads, by syscall: on nixos insmod/modprobe/rmmod live in the
  # store, so path watches on /sbin/* match nothing
  ++ forArchs (a: "-a always,exit -F arch=${a} -S init_module,finit_module,delete_module -k modules");

  standard =
    forArchs (a: "-a always,exit -F arch=${a} -S execve,execveat -F euid=0 ${byUser} -k root-exec")
    # the rules above only follow logins, so a compromised daemon would leave
    # no trail. logging every root exec by a service is far too loud; what a
    # service account has no routine reason to do is come out of an exec as
    # root (su, sudo, pkexec, any setuid binary), and that's rare enough to keep.
    ++ forArchs (
      a: "-a always,exit -F arch=${a} -S execve,execveat -F euid=0 -F uid!=0 -F auid=unset -k daemon-escalation"
    )
    ++ perArch {
      b64 = idCalls;
      b32 = "${idCalls},setuid32,setgid32,setreuid32,setregid32,setresuid32,setresgid32";
      tail = "${byUser} -k id-change";
    }
    ++ forArchs (a: "-a always,exit -F arch=${a} -S capset ${byUser} -k id-change")
    ++ perArch {
      b64 = "adjtimex,clock_adjtime";
      b32 = "adjtimex,clock_adjtime,clock_adjtime64";
      tail = "${byUser} -k time";
    }
    ++ [ "-w /root/.ssh -p wa -k root-ssh" ];

  verbose =
    forArchs (a: "-a always,exit -F arch=${a} -S execve,execveat -k exec")
    ++ [ "-a always,exit -F arch=b64 -S socket -k socket" ];
in
{
  config = lib.mkIf cfg.enable {
    # "lock" loads the rules and then makes them immutable (-e 2)
    security.audit.enable = if cfg.immutable then "lock" else true;
    # auditd keeps the trail in /var/log/audit instead of only the journal
    security.auditd.enable = true;
    security.audit.rules =
      minimal
      ++ lib.optionals (atLeast "standard") standard
      ++ lib.optionals (atLeast "verbose") verbose
      ++ cfg.extraRules;
  };
}
