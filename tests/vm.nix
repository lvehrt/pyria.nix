# boots pyria's defaults, fortress and eacCompat in qemu and checks that the
# running kernel actually ended up in the state the options promise:
# cmdline, lockdown level, active lsms, sysctls, userns, audit rules, nix
# daemon settings, escalation tool.
{
  pkgs,
  pyriaModules,
  profiles,
}:
let
  node = profile: {
    imports = pyriaModules ++ [ profile ];
    pyria.enable = true;
    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;
    users.users.alice = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
    };
  };

  # shared assertions, then per-profile ones
  common = ''
    import re
    import shlex

    def sysctl(m, key):
        return m.succeed(f"sysctl -n {key}").strip()

    def expect_sysctl(m, key, want):
        got = sysctl(m, key)
        assert got == str(want), f"{m.name}: {key} = {got}, want {want}"

    def cmdline(m):
        return m.succeed("cat /proc/cmdline").split()

    def lockdown(m):
        # e.g. "none integrity [confidentiality]"
        out = m.succeed("cat /sys/kernel/security/lockdown")
        return out.split("[")[1].split("]")[0]

    def as_alice(m, cmd):
        return f"runuser -u alice -- sh -c {shlex.quote(cmd)}"

    def check_common(m, apparmor=True):
        m.wait_for_unit("multi-user.target")
        cl = cmdline(m)
        for p in ["init_on_free=1", "slab_nomerge", "module.sig_enforce", "iommu=force",
                  "bdev_allow_write_mounted=0", "vsyscall=none", "debugfs=off", "pti=on"]:
            assert p in cl, f"{m.name}: {p} missing from cmdline"
        lsms = m.succeed("cat /sys/kernel/security/lsm").strip().split(",")
        for l in ["lockdown", "yama", "landlock", "bpf"] + (["apparmor"] if apparmor else []):
            assert l in lsms, f"{m.name}: lsm {l} not active ({lsms})"
        expect_sysctl(m, "kernel.kptr_restrict", 2)
        expect_sysctl(m, "kernel.dmesg_restrict", 1)
        expect_sysctl(m, "kernel.io_uring_disabled", 1)
        expect_sysctl(m, "kernel.unprivileged_bpf_disabled", 1)
        expect_sysctl(m, "kernel.kexec_load_disabled", 1)
        expect_sysctl(m, "fs.protected_regular", 2)
        expect_sysctl(m, "kernel.warn_limit", 100)
        # audit: the standard level loaded, with b32 rules unless ia32 is off
        m.wait_for_unit("audit-rules-nixos.service")
        rules = m.succeed("auditctl -l")
        # auditctl -l prints watches as "-k name" and syscall rules as "key=name"
        has_key = lambda k: re.search(rf"(-k |key=){k}$", rules, re.M) is not None
        for k in ["identity", "sudoers", "kexec", "time", "modules", "root-exec", "daemon-escalation", "id-change", "root-ssh"]:
            assert has_key(k), f"{m.name}: audit rule {k} not loaded:\n{rules}"
        assert not has_key("exec") and not has_key("socket"), f"{m.name}: verbose audit rules loaded at standard"
        # escalation: sudo-rs, wheel-only
        m.succeed("sudo --version | grep -qi sudo-rs")
        # wheel-only: alice is in wheel, a non-wheel user cannot even exec it
        m.succeed("useradd -m bob")
        m.fail("runuser -u bob -- /run/wrappers/bin/sudo --version")
        # time: chrony with nts, and only authenticated sources
        conf = m.succeed("systemctl show -p ExecStart --value chronyd | grep -o '/nix/store/[^ ;]*chrony.conf' | head -1").strip()
        m.succeed(f"grep -q '^authselectmode require' {conf}")
        m.succeed(f"grep -q 'nts' {conf}")
        # dns: resolved is the resolver and it insists on tls
        m.wait_for_unit("systemd-resolved.service")
        m.succeed("resolvectl status | grep -q '+DNSOverTLS'")
        # blocked modules can't be loaded by hand either, and perf sits at
        # the strictest level this kernel implements
        m.fail("modprobe sctp")
        expect_sysctl(m, "kernel.perf_event_paranoid", 2)
        expect_sysctl(m, "vm.swappiness", 1)
        # no core dumps
        m.succeed("systemd-analyze cat-config systemd/coredump.conf | grep -q '^Storage=none'")
  '';

  # apparmor = false for kernels built without it (fedora's, under eacCompat)
  testWith =
    { apparmor ? true }:
    name: profile: script:
    pkgs.testers.runNixOSTest {
      name = "pyria-${name}";
      # pyria adds an overlay (apparmor.nix), so nodes need their own pkgs
      node.pkgsReadOnly = false;
      nodes.machine = node profile;
      testScript = common + ''
        start_all()
        m = machine
        check_common(m, apparmor=${if apparmor then "True" else "False"})
      '' + script;
    };
  test = testWith { };
in
{
  defaults = test "defaults" profiles.defaults ''
    assert lockdown(m) == "confidentiality", lockdown(m)
    assert "ia32_emulation=0" not in cmdline(m)
    expect_sysctl(m, "kernel.yama.ptrace_scope", 1)
    assert int(sysctl(m, "user.max_user_namespaces")) > 0
    m.succeed(as_alice(m, "unshare -U true"))
    m.succeed("grep -q hardened /etc/ld-nix.so.preload")
    m.succeed("grep -q '^sandbox = true' /etc/nix/nix.conf")
    m.succeed("grep -q '^allowed-users = root @wheel' /etc/nix/nix.conf")
    m.fail("grep -qw nosmt /proc/cmdline")
  '';

  fortress = test "fortress" profiles.fortress ''
    assert lockdown(m) == "confidentiality", lockdown(m)
    cl = cmdline(m)
    for p in ["ia32_emulation=0", "nosmt", "slab_debug=FZP", "l1tf=full,nosmt"]:
        assert p in cl, f"fortress: {p} missing"
    expect_sysctl(m, "kernel.yama.ptrace_scope", 3)
    expect_sysctl(m, "user.max_user_namespaces", 0)
    m.fail(as_alice(m, "unshare -U true"))
    m.fail("unshare -U true")  # root too
    m.succeed("grep -q '^sandbox = false' /etc/nix/nix.conf")
    m.succeed("grep -q '^allowed-users = root @wheel' /etc/nix/nix.conf")
    # no b32 rules when the 32-bit entry point is gone
    assert "arch=b32" not in m.succeed("auditctl -l")
  '';

  eac = testWith { apparmor = false; } "eac" profiles.eac ''
    # fedora's signed kernel, and its modules load under module.sig_enforce
    # (so their signatures survived unpacking) without tainting it
    assert m.succeed("uname -r").strip().endswith(".fc45.x86_64"), m.succeed("uname -r")
    m.succeed("modprobe dummy && test -d /sys/module/dummy")
    expect_sysctl(m, "kernel.tainted", 0)
    # literal strings epic's launcher and the game look for
    for p in ["lockdown=integrity", "iommu.passthrough=0", "intel_iommu=on",
              "sysctl.kernel.kexec_load_disabled=1"]:
        assert p in cmdline(m), f"{p} missing from cmdline"
    # userspace eac's installer and GE-Proton rely on
    m.succeed("test -u /run/wrappers/bin/pkexec")
    m.succeed("test -e /lib64/ld-linux-x86-64.so.2 && test -e /lib/ld-linux.so.2")
    m.succeed("test -e /run/current-system/sw/share/nix-ld/lib/libX11.so.6")
    m.succeed("test -e /run/current-system/sw/share/nix-ld32/lib/libX11.so.6")
    m.succeed("test -e /run/current-system/sw/share/nix-ld32/lib/ld.so")
    m.succeed("systemctl is-enabled systemd-sysext.service")
    # the fhs parents eac's installer expects on a writable /usr
    m.succeed("test -d /usr/lib/systemd/system && test -d /usr/local/bin")
    m.fail("test -e /usr/lib/systemd/system/sockets.target.d")
    m.wait_for_unit("systemd-binfmt.service")
    m.succeed("test -e /proc/sys/fs/binfmt_misc/appimage_type_2")
    m.succeed("test -e /sys/kernel/btf/vmlinux")
    lsms = m.succeed("cat /sys/kernel/security/lsm").strip().split(",")
    assert "apparmor" not in lsms, lsms
    assert lockdown(m) == "integrity", lockdown(m)
    assert "ia32_emulation=0" not in cmdline(m)
    m.succeed(as_alice(m, "unshare -U true"))
    m.fail("test -s /etc/ld-nix.so.preload")
    m.succeed("grep -q '^sandbox = true' /etc/nix/nix.conf")
    assert "arch=b32" in m.succeed("auditctl -l")
  '';

  userspace = test "userspace" profiles.userspace ''
    # hidepid: alice sees her own processes and nobody else's, while the
    # daemons that need the full picture still run
    assert "hidepid=invisible" in m.succeed("findmnt -no OPTIONS /proc")
    m.succeed(as_alice(m, "test -d /proc/self"))
    m.fail(as_alice(m, "test -e /proc/1"))
    m.succeed("test -e /proc/1")
    m.succeed("systemctl is-active systemd-logind.service")
    m.succeed("loginctl list-sessions")
    m.succeed("systemctl start polkit.service")
    # noexec scratch space: the same script runs from /root and not from there
    m.succeed("printf '#!/bin/sh\\nexit 0\\n' > /root/t && chmod +x /root/t && /root/t")
    for mnt in ["/dev/shm", "/tmp"]:
        opts = m.succeed(f"findmnt -no OPTIONS {mnt}")
        assert "noexec" in opts and "nosuid" in opts and "nodev" in opts, f"{mnt}: {opts}"
        m.succeed(f"cp /root/t {mnt}/t && chmod +x {mnt}/t")
        m.fail(f"{mnt}/t")
    # audit rules are locked: enabled 2, and a change is refused
    assert "enabled 2" in m.succeed("auditctl -s")
    m.fail("auditctl -D")
    # allocator: preloaded everywhere except inside an exempt package
    m.succeed("grep -q hardened_malloc /proc/self/maps")
    assert m.succeed("malloc-probe || true").strip() == "0"
    assert m.succeed(as_alice(m, "malloc-probe || true")).strip() == "0"
    # sshd: keys only
    conf = m.succeed("sshd -T").lower()
    assert "passwordauthentication no" in conf and "kbdinteractiveauthentication no" in conf, conf
    assert "maxauthtries 3" in conf, conf
  '';
}
