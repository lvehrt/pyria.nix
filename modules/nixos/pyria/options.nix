{ lib, config, options, ... }:
{
  options.pyria = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Enable Pyria, an experiment for secure declarative environments";
    };
    # compileFromSource = {
    #   enable = lib.mkOption {
    #     type = lib.types.bool;
    #     default = false;
    #     example = true;
    #     description = "Compile every package and derivation locally";
    #   };
    # };
    kernel = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = config.pyria.enable;
        example = true;
        description = "Enable Kernel-level hardening";
      };
      eacCompat = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          (BETA) Make this configuration meet Easy Anti-Cheat Linux v2's
          requirements, relaxing only what it and Steam/Proton need:
          - Fedora's signed kernel and modules (pkgs/fedora-eac) instead of
            a nixpkgs kernel: EAC v2 requires a kernel signed by a well-known
            key. No out-of-tree modules (nvidia included), no kernel patches.
          - lockdown=integrity instead of confidentiality, set explicitly as
            EAC v2 requires. integrity still blocks unsigned modules,
            /dev/mem, kexec and hibernation.
          - no AppArmor: Fedora's kernel is built without it. landlock, yama,
            lockdown and the bpf lsm stay.
          - no hardened_malloc preload (an LD_PRELOAD'd allocator in every
            game process breaks some games and looks like injection).
          - user namespaces and 32-bit syscalls stay on (pressure-vessel and
            the Steam client need them), even under "fortress".
          - setuid pkexec (EAC's installer asks for root through it), the
            AppImage binfmt handler, nix-ld with GE-Proton's libraries
            (64- and 32-bit), and systemd-sysext at boot: the launcher runs
            GE-Proton straight on the host, see kernel/eac-runtime.nix.
          Booting it through a chain EAC accepts is pyria.boot.eac's job (a
          separate "eac" specialisation entry). See kernel/eac.nix.
        '';
      };
      flavor = lib.mkOption {
        # "hardened" is kept in the enum only so old configs get a clear
        # assertion instead of an enum error, see kernel/flavor.nix
        type = lib.types.enum [ "mainline" "lts" "hardened" ];
        default = "mainline";
        description = ''
          Which kernel to use: "mainline" (linuxPackages_latest) or "lts"
          (linuxPackages). "hardened" (linux-hardened) is no longer available,
          nixpkgs dropped it in 26.05 for lack of maintenance.
        '';
      };
      config = lib.mkOption {
        # "hardened" was the old name of "common"
        type = lib.types.enum [ "common" "hardened" "fortress" ];
        default = "common";
        apply = v: if v == "hardened" then "common" else v;
        description = "Which set of kernel sysctls and commandline arguments to use";
      };
      userNamespaces = lib.mkOption {
        type = lib.types.bool;
        default = config.pyria.kernel.config != "fortress" || config.pyria.kernel.eacCompat;
        defaultText = lib.literalExpression ''config.pyria.kernel.config != "fortress" || config.pyria.kernel.eacCompat'';
        description = ''
          Allow user namespace creation. Browsers (chromium/firefox sandboxes),
          flatpak, bubblewrap, proton/steam's pressure-vessel and rootless
          containers all need them, so they're on unless running "fortress".
          When off, user.max_user_namespaces is 0 for everyone (root can raise
          it again at runtime) and the nix build sandbox has to be disabled.
        '';
      };
      disableIa32 = lib.mkOption {
        type = lib.types.bool;
        default = config.pyria.kernel.config == "fortress" && !config.pyria.kernel.eacCompat;
        defaultText = lib.literalExpression ''config.pyria.kernel.config == "fortress" && !config.pyria.kernel.eacCompat'';
        description = ''
          Boot with ia32_emulation=0, removing the 32-bit syscall entry points
          (a recurring source of kernel bugs). Breaks every 32-bit binary:
          Steam's client, most of Proton/Wine's 32-bit side, old games.
          Off unless running "fortress".
        '';
      };
      blockedModules = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [
          # protocols that fell out of mainstream use and keep collecting cves
          "dccp" "sctp" "rds" "rds_tcp" "tipc"
          "n-hdlc" "ax25" "netrom" "x25"
          "rose" "decnet" "econet" "af_802154"
          "ipx" "appletalk" "atm" "can"
          "rxrpc"
          # the af_alg aead interface ("copy fail"). its siblings algif_hash
          # and algif_skcipher are left alone on purpose: iwd, bluez and
          # cryptsetup's luks2 keyslot handling all use them.
          "algif_aead"
          # ipsec esp. neither wireguard-based vpns nor tailscale use it
          "esp4" "esp6"
        ];
        description = ''
          Kernel modules that can never be loaded: each is blacklisted (no
          autoload through its aliases) and gets a modprobe `install` line
          that fails, so an explicit modprobe or a dependency can't bring it
          in either. Replace the list to drop one you need (for example
          `can` for automotive work, `sctp` for telecom stacks):

            pyria.kernel.blockedModules =
              lib.remove "sctp" options.pyria.kernel.blockedModules.default;
        '';
      };
      amd.sme = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Enables mem_encrypt=on on AMD CPUs. This breaks cards and drivers 
          that rely on DMA and don't understand it, notably `amdgpu`, as soon
          as SMEE is enabled in the BIOS.

          **This option breaks amdgpu. Enable TSME in your BIOS instead of 
          this if you can.**
        '';
      };
    };
    nix.localBuilds = lib.mkOption {
      type = lib.types.enum [ "sandboxed" "unsandboxed" "none" ];
      default = if config.pyria.kernel.userNamespaces then "sandboxed" else "unsandboxed";
      defaultText = lib.literalExpression ''if config.pyria.kernel.userNamespaces then "sandboxed" else "unsandboxed"'';
      description = ''
        How this machine builds derivations. The nix sandbox needs user
        namespaces, and user.max_user_namespaces=0 (pyria.kernel.userNamespaces
        = false, the fortress default) stops root too, so there is no way to
        keep both.
        - "sandboxed": the nixos default. Needs user namespaces.
        - "unsandboxed": builds run as nixbld users with no sandbox, so a
          malicious derivation can read anything world-readable and reach the
          network. Only root and wheel may talk to the nix daemon at all,
          which keeps untrusted users from submitting derivations.
        - "none": no local builds (max-jobs = 0). Closures are built on
          another machine and copied over (nixos-rebuild --build-host,
          deploy-rs, colmena). The strongest choice for a fortress machine
          that doesn't need to build.
      '';
    };
    nix.warnTrustedUsers = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Warn at build time when nix.settings.trusted-users lists anyone but
        root. A trusted user can make the nix daemon run code as root, so the
        account is root-equivalent without a password prompt.
      '';
    };
    services = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options.harden = lib.mkEnableOption "pyria's systemd sandboxing baseline for this service";
        options.maxExposure = lib.mkOption {
          type = lib.types.nullOr (lib.types.numbers.between 0 10);
          default = null;
          example = 3.5;
          description = ''
            Fail the system build if `systemd-analyze security` rates this
            service's exposure above this value (0 = fully locked down,
            10 = no sandboxing). Set it to the current score after hardening
            a service so a later change to the service's module, or to its
            overrides, can't quietly loosen it. Checked offline, against the
            generated unit file, inside bubblewrap: the machine that builds
            the system needs user namespaces for the check to run.
          '';
        };
      });
      default = { };
      example = lib.literalExpression ''{ jellyfin.harden = true; }'';
      description = ''
        Apply a systemd hardening baseline (see security/services.nix) to
        named, existing services. Every setting is mkDefault, so anything the
        service's own module sets wins; override others per service through
        systemd.services.<name>.serviceConfig.
      '';
    };
    security = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = config.pyria.enable;
        example = true;
        description = "Enable Pyria's security overrides.";
      };
      network = {
        dot = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = config.pyria.security.enable;
            description = "Enable System-wide DNS over TLS";
          };
          servers = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ "9.9.9.9#dns.quad9.net" "149.112.112.112#dns.quad9.net" ];
            description = "Select DoT servers.";
          };
        };
        tailscale = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Configure network policies to securely enable Tailscale";
          };
        };
      };
      apparmor = {
        enable = lib.mkOption {
          type = lib.types.bool;
          # fedora's kernel (eacCompat) is built without apparmor
          default = config.pyria.security.enable && !config.pyria.kernel.eacCompat;
          defaultText = lib.literalExpression "config.pyria.security.enable && !config.pyria.kernel.eacCompat";
          description = ''
            Use an experimental AppArmor + apparmor.d patch built for Nix
            support (WIP). Off under pyria.kernel.eacCompat, whose Fedora
            kernel doesn't build AppArmor.
          '';
        };
        strict = lib.mkOption {
          type = lib.types.bool;
          default = config.pyria.security.apparmor.enable;
          description = "Use stricter AppArmor settings";
        };
        apparmorD = lib.mkOption {
          type = lib.types.bool;
          default = options.security.apparmor ? apparmor-d;
          defaultText = lib.literalExpression "options.security.apparmor ? apparmor-d";
          description = ''
            Load apparmor.d through apparmor.nix's module
            (security.apparmor.apparmor-d: upstream profiles with exact
            store-path attachments and a build-time overlap check). On by
            default when that module is present, which pyria imports
            automatically from an apparmor-nix input that exports
            nixosModules.default. Otherwise pyria falls back to the older
            apparmor-d-nix package, if the overlay provides it.
          '';
        };
        dbusMediation = lib.mkOption {
          type = lib.types.bool;
          default = false;
          example = true;
          description = ''
            Run the system bus on dbus-daemon instead of dbus-broker so
            apparmor profiles can mediate d-bus messages. nixpkgs builds
            dbus-broker without apparmor support, so under broker (the nixos
            default) only file and capability rules apply.

            Off by default: broker is faster and is what nixos tests against,
            the profiles pyria loads today don't carry dbus rules worth
            enforcing yet, and dbus-daemon needs a setuid launch helper, so
            it can't be combined with noSetuidWrappers. Switching the
            implementation takes a reboot (nixos-rebuild refuses to switch
            it live). Turn it on once the loaded policy has dbus rules.
          '';
        };
        restrictUnconfined = lib.mkOption {
          type = lib.types.bool;
          default = config.pyria.security.apparmor.enable;
          defaultText = lib.literalExpression "config.pyria.security.apparmor.enable";
          description = ''
            Set kernel.apparmor_restrict_unprivileged_unconfined=1: unprivileged
            unconfined processes can't change_profile/aa-exec into other
            profiles, so they can't hop into a more permissive profile (for
            example one allowed to create user namespaces). Upstream since
            6.x; the sysctl only registers when apparmor is an active LSM.

            Turn it off if unprivileged users rely on aa-exec, or a sandbox
            launcher switches profiles from an unconfined parent.
          '';
        };
      };
      audit = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = config.pyria.security.enable;
          description = "Enable auditing.";
        };
        level = lib.mkOption {
          type = lib.types.enum [ "minimal" "standard" "verbose" ];
          default = "standard";
          description = ''
            How much the kernel audit log records (see security/audit.nix):
            - "minimal": changes to accounts and sudoers, kernel module
              loads, kexec and clock changes. Near-silent on a healthy system.
            - "standard": minimal, plus every command a logged-in user runs as
              root and every uid/gid/capability change they make, and ssh key
              changes for root. The useful trail after a compromise, at a
              volume a desktop can keep.
            - "verbose": standard, plus every execve and every socket() by
              anyone. Thousands of records a minute on a busy machine; for
              servers with a log shipper, or short investigations.
            32-bit (b32) variants of the exec and module rules are added
            unless pyria.kernel.disableIa32 removes that syscall entry point.
          '';
        };
        extraRules = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          description = "Extra audit rules";
        };
        immutable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          example = true;
          description = ''
            Lock the audit configuration once it is loaded (`-e 2`). Nobody,
            root included, can then change or remove rules or turn auditing
            off until the next boot, so an intruder can't blind the log
            before acting. The cost: a rebuild that changes audit rules only
            takes effect after a reboot (the reload fails on `switch`).
          '';
        };
      };
      nts = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = config.pyria.security.enable;
          description = ''
            Sync time with chrony over NTS (authenticated NTP) instead of
            plain, spoofable NTP via timesyncd.
          '';
        };
        servers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "time.cloudflare.com" "nts.netnod.se" "ptbtime1.ptb.de" ];
          description = ''
            NTS-capable time servers. Egress needed: tcp 4460 (NTS key
            exchange) and udp 123 (NTP itself) to each of them. With an
            outbound firewall, allow both or chrony never gets a key and the
            clock stops being disciplined (it doesn't fall back to plain NTP).
          '';
        };
        minSources = lib.mkOption {
          type = lib.types.ints.positive;
          default = 2;
          description = ''
            How many authenticated sources must agree before chrony adjusts
            the clock, so a single compromised or misbehaving server can't
            move it alone. Must not exceed the number of servers.
          '';
        };
      };
      swap = {
        warnUnencrypted = lib.mkOption {
          type = lib.types.bool;
          default = config.pyria.security.enable;
          description = ''
            Warn about swapDevices that are neither randomEncryption'd nor on
            a /dev/mapper (e.g. luks) device. swap holds whatever was paged
            out: keys, passwords, decrypted files.
          '';
        };
        zram = lib.mkOption {
          type = lib.types.bool;
          default = false;
          example = true;
          description = ''
            Use compressed swap in ram (zramSwap) instead of, or before, disk
            swap. nothing paged out ever reaches the disk.
          '';
        };
      };
      escalation = lib.mkOption {
        type = lib.types.enum [ "sudo" "sudo-rs" "run0" ];
        default = "sudo-rs";
        description = ''
          Which privilege escalation tool to use. "sudo-rs" (the default) is
          the memory-safe rewrite; "sudo" keeps the original; "run0" is
          systemd's, which needs no setuid binary at all (it asks polkit, and
          the command runs as a transient unit). sudo/sudo-rs are restricted
          to wheel either way. setuid escalation is meant to go away
          eventually, so run0 is the path to move to. Ignored when
          noSetuidWrappers is on.
        '';
      };
      sudoShim = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          example = true;
          description = ''
            With escalation = "run0", also provide a `sudo` command that
            forwards to run0, so scripts and muscle memory keep working
            without a setuid sudo. Uses `package` when set, otherwise nixpkgs'
            own run0 sudo-shim.
          '';
        };
        package = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          default = null;
          example = lib.literalExpression "inputs.pyria-rs.packages.\${system}.pyria-sudo";
          description = ''
            A non-setuid sudo replacement that provides bin/sudo, such as
            pyria.rs' pyria-sudo once it ships. null uses nixpkgs'
            security.run0.sudo-shim.
          '';
        };
      };
      # appliance-only knobs. they're great on a kiosk, router or headless
      # server and will lock you out of (or break) a desktop, so they never
      # follow pyria.enable.
      lockKernelModules = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Disable kernel module loading once boot settles (modules_disabled=1).
          Anything plugged in later only works if its driver is already in
          boot.kernelModules. Not for machines that hotplug arbitrary hardware.
        '';
      };
      noSetuidWrappers = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Remove every setuid/setgid wrapper (sudo, su, passwd, ping,
          fusermount, unix_chkpwd, ...). Only for non-interactive machines
          administered as root over a separate channel (e.g. tailscale ssh):
          on anything with a human login this locks you out.
        '';
      };
      usbguard = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Block usb devices by default (badusb, rubber-ducky style attacks).
          Devices present when usbguard starts are allowed; anything plugged in
          later is blocked until a rule allows it. Write real rules with
          `usbguard generate-policy` into services.usbguard.rules.
        '';
      };
      immutableEtc = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Build /etc as a read-only overlay (system.etc.overlay, mutable =
          false) with static users (userborn, users.mutableUsers = false).
          Nothing, not even root, can edit /etc at runtime. On impermanent
          roots, /var/lib/nixos must be persisted, or uids get reassigned.
        '';
      };
      hidepid = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          (EXPERIMENTAL) Mount /proc with hidepid=invisible: a user only sees
          their own processes, so one account can't read another's command
          lines or even learn what it is running. Members
          of the `proc` group are exempt; logind, polkit and rtkit are put in
          it because they have to look at other users' processes.

          Opt-in: systemd doesn't support a system-wide hidepid and anything
          else that inspects foreign processes (monitoring agents, some
          desktop portals) needs the `proc` group too. Per-service, the
          supported route is ProtectProc=invisible, which
          pyria.services.<name>.harden already sets.
        '';
      };
      noexec = {
        shm = lib.mkOption {
          type = lib.types.bool;
          default = false;
          example = true;
          description = ''
            Mount /dev/shm noexec. It is world-writable and already
            nosuid,nodev; noexec removes it as a place to drop and run a
            payload. Breaks software that maps executable memory from shm
            files (some jits and emulators).
          '';
        };
        tmp = lib.mkOption {
          type = lib.types.bool;
          default = false;
          example = true;
          description = ''
            Mount a tmpfs on /tmp with nosuid,nodev,noexec (sized by
            boot.tmp.tmpfsSize). pyria mounts it itself, so boot.tmp.useTmpfs
            has to stay off. Breaks whatever executes out of /tmp: some
            installers, appimage extraction, build systems told to use /tmp.
            nix builds are unaffected (they run under /nix/var/nix/builds).
          '';
        };
      };
      ssh.harden = lib.mkOption {
        type = lib.types.bool;
        default = config.pyria.security.enable;
        defaultText = lib.literalExpression "config.pyria.security.enable";
        description = ''
          Defaults for sshd, applied only where services.openssh is enabled
          and all overridable: key-only logins (no password or
          keyboard-interactive authentication), three authentication attempts
          per connection and a 30 second login window. Make sure an
          authorized key is in place before deploying this to a machine you
          reach with a password.
        '';
      };
      allocator = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = config.pyria.security.enable && !config.pyria.kernel.eacCompat;
          defaultText = lib.literalExpression "config.pyria.security.enable && !config.pyria.kernel.eacCompat";
          description = "Replace your system allocator with hardened_malloc";
        };
        exempt = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = [ ];
          example = lib.literalExpression "[ pkgs.chromium pkgs.signal-desktop ]";
          description = ''
            Packages to install with the hardened allocator switched off, for
            programs that crash or crawl under it (chromium and electron
            apps, mostly). Each is wrapped so its binaries and .desktop
            entries start in a mount namespace where the preload file is
            empty, and the wrapped package is added to
            environment.systemPackages; don't also install the original.

            The wrapper uses bubblewrap, so it needs user namespaces, and the
            program runs with no_new_privs (setuid helpers such as sudo don't
            work from inside it). For packages installed some other way
            (home-manager, a user profile) the same wrapper is exported as
            `pyria.lib.exemptFromAllocator pkgs <package>`.
          '';
        };
      };
    };
  };
}