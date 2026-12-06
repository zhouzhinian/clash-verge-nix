{
  config,
  lib,
  pkgs,
  ...
}:

{
  # nixpkgs still ships its own `programs.clash-verge` module (bound to the
  # 2.5.2 package). 2.5.10 changed the service name and its runtime
  # directory, so this flake replaces that module instead of augmenting it.
  disabledModules = [ "programs/clash-verge.nix" ];

  options.programs.clash-verge = {
    enable = lib.mkEnableOption "Clash Verge";
    package = lib.mkOption {
      type = lib.types.package;
      description = ''
        The clash-verge package to use. Defaults to `pkgs.clash-verge-rev`,
        which this flake's `nixosModules.default` overrides to the
        package built from this repository.
      '';
      default = pkgs.clash-verge-rev;
      defaultText = lib.literalExpression "pkgs.clash-verge-rev";
    };
    serviceMode = lib.mkEnableOption "Service Mode";
    tunMode = lib.mkEnableOption "" // {
      description = ''
        Whether to set the capabilities required for TUN mode.

        Without these capabilities, Clash Verge's DNS settings will not work in TUN mode.

        When enabled, reverse path filtering will be set to loose instead of strict.
      '';
    };
    autoStart = lib.mkEnableOption "Clash Verge auto launch";
    group = lib.mkOption {
      type = lib.types.str;
      example = "wheel";
      default = "users";
      description = ''
        The group to grant access to clash-verge-rev's service socket
        and shared core execution lock.

        For better security, you should set a group that only contains
        users who need to access clash-verge-rev's service socket.
      '';
    };
  };

  config =
    let
      cfg = config.programs.clash-verge;
    in
    lib.mkIf cfg.enable {

      environment.systemPackages = [
        cfg.package
        (lib.mkIf cfg.autoStart (
          pkgs.makeAutostartItem {
            name = "clash-verge";
            package = cfg.package;
          }
        ))
      ];

      security.wrappers.clash-verge = lib.mkIf cfg.tunMode {
        owner = "root";
        group = "root";
        capabilities = "cap_net_bind_service,cap_net_raw,cap_net_admin=+ep";
        source = "${lib.getExe cfg.package}";
      };

      assertions = [
        {
          assertion =
            cfg.tunMode
            ->
              config.networking.firewall.checkReversePath != true
              && config.networking.firewall.checkReversePath != "strict";
          message = ''
            {option}`programs.clash-verge.tunMode` requires {option}`networking.firewall.checkReversePath`
            to be set to `false` or `"loose"`.
          '';
        }
      ];

      networking.firewall.checkReversePath = lib.mkIf cfg.tunMode (lib.mkDefault "loose");

      # 预编译产物：CI（.github/workflows/cache.yml）会把构建结果推到 Cachix，
      # 命中缓存的系统直接下载，不必从源码编译（16 核约 24 分钟）。
      # 只追加只读 substituter，不替换 cache.nixos.org；mkDefault 允许用户覆盖。
      nix.settings.extra-substituters = lib.mkDefault [
        "https://clash-verge-nix.cachix.org"
      ];
      nix.settings.extra-trusted-public-keys = lib.mkDefault [
        "clash-verge-nix.cachix.org-1:g+AqiCs2ufjhX/u3EH82Zwxt29ie3k5eWuep/LFN7qc="
      ];

      # The execution lock must also exist while only a Sidecar is running.
      systemd.tmpfiles.rules = [
        "d /run/clash-verge-service 0755 root root -"
        "f /run/clash-verge-service/core-execution.lock 0660 root ${cfg.group} -"
      ];

      # The client checks for the upstream clash-verge-service.service unit by name.
      systemd.services.clash-verge-service = lib.mkIf cfg.serviceMode {
        enable = true;
        description = "Clash Verge Service Mode";
        serviceConfig = {
          ExecStart = "${cfg.package}/bin/clash-verge-service";
          Restart = "on-failure";
          Group = cfg.group;
          ProtectSystem = "strict";
          # tmpfiles keeps the shared lock available independently of this service.
          ReadWritePaths = [ "/run/clash-verge-service" ];
          NoNewPrivileges = true;
          ProtectHostname = true;
          ProtectProc = "invisible";
          ProcSubset = "pid";
          SystemCallArchitectures = "native";
          PrivateTmp = true;
          PrivateMounts = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          LockPersonality = true;
          RestrictRealtime = true;
          StateDirectory = "clash-verge-service";
          ProtectClock = true;
          MemoryDenyWriteExecute = true;
          RestrictSUIDSGID = true;
          RestrictNamespaces = [ "~user cgroup mnt uts" ];
          RestrictAddressFamilies = [
            "AF_INET AF_INET6 AF_NETLINK AF_PACKET AF_UNIX"
          ];
          CapabilityBoundingSet = [
            "CAP_NET_ADMIN CAP_NET_RAW CAP_SYS_ADMIN CAP_DAC_OVERRIDE CAP_FOWNER CAP_SETUID CAP_SETGID CAP_CHOWN CAP_MKNOD"
          ];
          SystemCallFilter = [
            # @privileged includes @chown; the service needs fchown/lchown to
            # hand per-user IPC sockets over to their owners.
            "~@aio @clock @cpu-emulation @debug @keyring @memlock @module @mount @obsolete @pkey @privileged @raw-io @reboot @sandbox @setuid @swap @timer"
            "@chown"
          ];
          SystemCallErrorNumber = "EPERM";
        };
        wantedBy = [ "multi-user.target" ];
      };
    };
}
