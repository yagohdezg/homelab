{ config, lib, pkgs, llm-agents, skillSources, ... }:

let
    cfg = config.homelab;
    system = pkgs.stdenv.hostPlatform.system;
    t3User = cfg.t3User;
    t3Group = cfg.t3Group;
    t3Uid = cfg.t3Uid;
    port = cfg.services.t3code.port;

    scratchDisk = "/mnt/disks/disk2";
    scratchRoot = "${scratchDisk}/t3";
    scratchBinds = {
        tmp = "/tmp";
        scratch = "/home/${t3User}/.t3/scratch";
        worktrees = "/home/${t3User}/.t3/worktrees";
        state = "/home/${t3User}/.local/state";
    };
    bindPaths = lib.mapAttrsToList (name: target: "${scratchRoot}/${name}:${target}") scratchBinds;

    agentRules = ../config/t3code/AGENTS.md;
    agentRulePaths = [
        ".claude/CLAUDE.md"
        ".config/opencode/AGENTS.md"
        ".gemini/GEMINI.md"
    ];

    t3code = import ../lib/t3code.nix {
        inherit lib llm-agents system;
    };
    claude-code = llm-agents.packages.${system}.claude-code;
    antigravity-cli = llm-agents.packages.${system}.antigravity-cli;
    opencode = llm-agents.packages.${system}.opencode;

    localSkills = lib.mapAttrs (name: _: ../local/agents/skills + "/${name}")
        (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../local/agents/skills));

    allSkills = localSkills // skillSources;

    skillDirs = [
        ".agents"
        ".agents/skills"
        ".claude"
        ".claude/skills"
        ".config"
        ".config/opencode"
        ".config/opencode/skills"
        ".gemini"
        ".gemini/config"
        ".gemini/config/skills"
    ];

    skillPrefixes = [
        ".agents/skills"
        ".claude/skills"
        ".config/opencode/skills"
        ".gemini/config/skills"
    ];

    devPackages = with pkgs; [
        t3code
        claude-code
        antigravity-cli
        opencode
        git
        gh
        ripgrep
        fd
        jq
        curl
        openssh
        vim
        tmux
        zip
        unzip
        gnutar
        gzip
        gnumake
        nodejs
        bun
        python3
        uv
        cargo
        rustc
        clippy
        rustfmt
        rust-analyzer
        gcc
        pkg-config
        just
        direnv
    ];
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    users.groups.${t3Group} = { };
    users.users.${t3User} = {
        isNormalUser = true;
        uid = t3Uid;
        group = t3Group;
        home = "/home/${t3User}";
        homeMode = "0700";
        linger = true;
        openssh.authorizedKeys.keys = cfg.openssh.authorizedKeys;
        packages = devPackages;
    };

    systemd.tmpfiles.rules =
        map (dir: "d /home/${t3User}/${dir} 0755 ${t3User} ${t3Group} -") skillDirs
        ++ lib.concatMap (prefix:
            lib.mapAttrsToList (name: path: "L+ /home/${t3User}/${prefix}/${name} - - - - ${path}") allSkills
        ) skillPrefixes
        ++ map (path: "L+ /home/${t3User}/${path} - - - - ${agentRules}") agentRulePaths;

    boot.kernelModules = [ "bfq" ];
    services.udev.extraRules = ''
        ACTION=="add|change", SUBSYSTEM=="block", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"
    '';

    nix.daemonCPUSchedPolicy = "idle";
    nix.daemonIOSchedClass = "idle";

    systemd.slices.agents = {
        description = "Low priority slice for coding agents";
        sliceConfig = {
            CPUWeight = 20;
            IOWeight = 20;
        };
    };

    systemd.slices."user-${toString t3Uid}" = {
        overrideStrategy = "asDropin";
        sliceConfig = {
            CPUWeight = 20;
            IOWeight = 20;
            CPUQuota = "600%";
            MemoryHigh = "8G";
            MemoryMax = "12G";
            MemorySwapMax = "1G";
        };
    };

    systemd.services.t3-scratch-dirs = {
        description = "Create hard disk directories for coding agents";
        requiredBy = [ "t3code.service" "user@${toString t3Uid}.service" ];
        before = [ "t3code.service" "user@${toString t3Uid}.service" ];
        unitConfig.RequiresMountsFor = [ scratchDisk ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.coreutils}/bin/install -d -m 0700 -o ${t3User} -g ${t3Group} ${scratchRoot} "
                + lib.concatMapStringsSep " " (name: "${scratchRoot}/${name}") (lib.attrNames scratchBinds);
        };
    };

    systemd.services."user@${toString t3Uid}" = {
        overrideStrategy = "asDropin";
        unitConfig.RequiresMountsFor = [ scratchDisk ];
        serviceConfig.BindPaths = bindPaths;
    };

    sops.secrets."qbit/apikey" = {};

    sops.templates."t3code.env" = {
        content = ''
            QBT_URL=http://127.0.0.1:8080
            QB_API_KEY=${config.sops.placeholder."qbit/apikey"}
            QBT_API_KEY=${config.sops.placeholder."qbit/apikey"}
        '';
        mode = "0400";
        owner = t3User;
        group = t3Group;
        restartUnits = [ "t3code.service" ];
    };

    systemd.services.t3code = {
        description = "T3 Code remote server";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" "wireguard-wg-hub.service" ];
        wants = [ "network-online.target" ];
        unitConfig.RequiresMountsFor = [ scratchDisk ];
        path = devPackages ++ [
            pkgs.bash
            pkgs.coreutils
            pkgs.findutils
            pkgs.gnugrep
            pkgs.gnused
            pkgs.gawk
            pkgs.diffutils
            pkgs.which
            config.nix.package
        ];
        environment = {
            HOME = "/home/${t3User}";
            USER = t3User;
            XDG_CONFIG_HOME = "/home/${t3User}/.config";
            XDG_DATA_HOME = "/home/${t3User}/.local/share";
            XDG_CACHE_HOME = "/home/${t3User}/.cache";
            T3CODE_HOME = "/home/${t3User}/.t3";
            T3CODE_PORT = toString port;
            T3CODE_NO_BROWSER = "true";
            T3CODE_TELEMETRY_ENABLED = "false";
            T3CODE_OTEL_SDK_DISABLED = "true";
            OTEL_SDK_DISABLED = "true";
            DO_NOT_TRACK = "1";
        };
        serviceConfig = {
            Type = "simple";
            User = t3User;
            Group = t3Group;
            WorkingDirectory = "/home/${t3User}";
            EnvironmentFile = config.sops.templates."t3code.env".path;
            ExecStart = "${t3code}/bin/t3 serve --host ${cfg.wireguard.serverAddress} --port ${toString port} --no-browser";
            Slice = "agents.slice";
            BindPaths = bindPaths;
            MemoryHigh = "10G";
            MemoryMax = "12G";
            MemorySwapMax = "2G";
            CPUQuota = "1000%";
            TasksMax = 1536;
            OOMScoreAdjust = 500;
            Restart = "on-failure";
            RestartSec = 5;
        };
    };
}
