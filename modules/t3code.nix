{ config, lib, pkgs, llm-agents, skillSources, ... }:

let
    cfg = config.homelab;
    system = pkgs.stdenv.hostPlatform.system;
    t3User = cfg.t3User;
    t3Group = cfg.t3Group;
    t3Uid = cfg.t3Uid;
    port = cfg.services.t3code.port;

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
        ) skillPrefixes;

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
            MemoryHigh = "12G";
            MemoryMax = "16G";
            CPUQuota = "1200%";
            TasksMax = 1536;
            OOMScoreAdjust = 500;
            Restart = "on-failure";
            RestartSec = 5;
        };
    };
}
