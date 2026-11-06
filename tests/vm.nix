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

    def check_common(m):
        m.wait_for_unit("multi-user.target")
        cl = cmdline(m)
        for p in ["init_on_free=1", "slab_nomerge", "module.sig_enforce", "iommu=force",
                  "bdev_allow_write_mounted=0", "vsyscall=none", "debugfs=off", "pti=on"]:
            assert p in cl, f"{m.name}: {p} missing from cmdline"
        lsms = m.succeed("cat /sys/kernel/security/lsm").strip().split(",")
        for l in ["lockdown", "yama", "landlock", "apparmor", "bpf"]:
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
        for k in ["identity", "sudoers", "kexec", "time", "modules", "root-exec", "id-change", "root-ssh"]:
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
        # no core dumps
        m.succeed("systemd-analyze cat-config systemd/coredump.conf | grep -q '^Storage=none'")
  '';

  test =
    name: profile: script:
    pkgs.testers.runNixOSTest {
      name = "pyria-${name}";
      # pyria adds an overlay (apparmor.nix), so nodes need their own pkgs
      node.pkgsReadOnly = false;
      nodes.machine = node profile;
      testScript = common + ''
        start_all()
        m = machine
        check_common(m)
      '' + script;
    };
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
    m.succeed("grep -q '^allowed-users = \\*' /etc/nix/nix.conf")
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

  eac = test "eac" profiles.eac ''
    assert lockdown(m) == "integrity", lockdown(m)
    assert "ia32_emulation=0" not in cmdline(m)
    m.succeed(as_alice(m, "unshare -U true"))
    m.fail("test -s /etc/ld-nix.so.preload")
    m.succeed("grep -q '^sandbox = true' /etc/nix/nix.conf")
    assert "arch=b32" in m.succeed("auditctl -l")
  '';
}
