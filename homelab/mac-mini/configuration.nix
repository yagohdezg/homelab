{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    textfileDir = "/var/lib/prometheus-node-exporter-textfile";
    fail2banMetrics = pkgs.writeShellApplication {
        name = "fail2ban-metrics";
        runtimeInputs = [ pkgs.fail2ban pkgs.gnused pkgs.findutils pkgs.coreutils ];
        text = builtins.readFile ../../scripts/fail2ban-metrics.sh;
    };
in {
    boot.loader.systemd-boot = {
        enable = true;
        configurationLimit = 3;
        graceful = true;
    };
    boot.loader.efi.canTouchEfiVariables = false;

    fileSystems."/".options = [ "noatime" ];

    services.journald.settings.Journal = {
        SystemMaxUse = "500M";
    };

    hardware.asahi.enable = true;
    hardware.asahi.extractPeripheralFirmware = false;

    boot.tmp.useTmpfs = true;
    boot.tmp.tmpfsSize = "50%";
    zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 50;
    };

    networking.hostName = cfg.hosts.mac-mini.hostName;
    console.keyMap = "es";
    time.timeZone = cfg.timezone;
    networking.useDHCP = lib.mkDefault true;
    networking.firewall.allowedTCPPorts = [ 22 ];
    networking.firewall.interfaces.wg0.allowedTCPPorts = [ 9100 9586 ];

    networking.nat = {
        enable = true;
        externalInterface = "end0";
        internalInterfaces = [ "wg0" ];
    };

    boot.kernel.sysctl = {
        "net.core.default_qdisc" = "fq";
        "net.ipv4.tcp_congestion_control" = "bbr";
    };

    sops.secrets."wireguard/mac_private_key" = {};

    networking.wireguard.interfaces.wg0 = {
        privateKeyFile = config.sops.secrets."wireguard/mac_private_key".path;
        ips = [ "${cfg.wireguard.macMiniIp}" ];
        listenPort = 51820;
        peers = map (peer: {
            publicKey = peer.publicKey;
            allowedIPs = [ "${peer.address}/32" ];
        }) cfg.wireguard.peers;
    };

    services.fail2ban = {
        enable = true;
        bantime = "24h";
        maxretry = 3;
        jails = {
            sshd.settings = {
                enabled = true;
                maxretry = 3;
            };
            nginx-http-auth.settings = {
                enabled = true;
                filter = "nginx-http-auth";
                maxretry = 5;
            };
            nginx-botsearch.settings = {
                enabled = true;
                maxretry = 5;
            };
        };
    };

    services.openssh = {
        enable = true;
        settings = {
            PasswordAuthentication = false;
            PermitRootLogin = "prohibit-password";
            KbdInteractiveAuthentication = false;
            MaxAuthTries = 3;
            MaxSessions = 5;
            ClientAliveInterval = 300;
            ClientAliveCountMax = 2;
        };
    };

    users.mutableUsers = false;
    users.users.server = {
        isNormalUser = true;
        extraGroups = [ "wheel" "networkmanager" ];
        openssh.authorizedKeys.keys = config.homelab.openssh.authorizedKeys;
    };

    security.sudo.wheelNeedsPassword = false;
    security.sudo.extraRules = [{
        users = [ "server" ];
        commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }];

    nix = {
        gc = {
            automatic = true;
            dates = "weekly";
            options = "--delete-older-than 7d";
        };
        settings = {
            auto-optimise-store = true;
            trusted-users = [ "server" ];
            experimental-features = [ "nix-command" "flakes" ];
            substituters = [
                "https://cache.nixos.org"
                "https://nix-community.cachix.org"
                "https://nixos-apple-silicon.cachix.org"
            ];
            trusted-public-keys = [
                "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
                "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
                "nixos-apple-silicon.cachix.org-1:8psDu5SA5dAD7qA0zMy5UT292TxeEPzIz8VVEr2Js20="
            ];
        };
    };

    environment.systemPackages = with pkgs; [
        git vim curl
        uv python3
    ];

    systemd.tmpfiles.rules = [
        "d ${textfileDir} 0755 root root -"
    ];

    systemd.services.fail2ban-metrics = {
        description = "Export fail2ban metrics to node_exporter textfile collector";
        after = [ "fail2ban.service" ];
        environment = {
            TEXTFILE_DIR = textfileDir;
        };
        serviceConfig = {
            Type = "oneshot";
            ExecStart = "${fail2banMetrics}/bin/fail2ban-metrics";
        };
    };

    systemd.timers.fail2ban-metrics = {
        description = "Export fail2ban metrics every minute";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "1min";
        };
    };

    services.prometheus.exporters = {
        node = {
            enable = true;
            port = 9100;
            listenAddress = "0.0.0.0";
            enabledCollectors = [ "systemd" "netdev" "filesystem" "cpu" "meminfo" "textfile" ];
            extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];
        };

        wireguard = {
            enable = true;
            port = 9586;
            listenAddress = "0.0.0.0";
            latestHandshakeDelay = true;
            withRemoteIp = false;
        };
    };

    documentation.enable = false;
    documentation.nixos.enable = false;

    system.stateVersion = "25.11";
}
