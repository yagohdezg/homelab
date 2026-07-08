{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    projectName = "observability";
    podman = import ../lib { inherit lib pkgs; };
    podmanExporter = pkgs.callPackage ../lib/podman-exporter.nix { };
in {
    networking.firewall.allowedTCPPorts = [ 
        3000
        9090
        9100
        9101
        9882
    ];

    # Prometheus Podman Exporter
    systemd.services.prometheus-podman-exporter = {
        enable = true;
        description = "Prometheus Podman Exporter";
        after = [ "podman.service" "podman.socket" ];
        wants = [ "podman.socket" ];
        
        serviceConfig = {
            Type = "simple";
            ExecStart = "${podmanExporter}/bin/prometheus-podman-exporter --web.listen-address :9882 --collector.enable-all --collector.enhance-metrics --collector.store_labels ";
            
            User = "server";
            Group = "podman"; 

            Environment = "CONTAINER_HOST=unix:///run/user/${toString config.users.users.server.uid}/podman/podman.sock";
            
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };

    # Prometheus Node Exporter
    services.prometheus.exporters = {
        node = {
            enable = true;
            port = 9100;
            listenAddress = "0.0.0.0";
            enabledCollectors = [ "systemd" "netdev" "filesystem" "cpu" "meminfo" ];
        };

        nut = {
            enable = true;
            port = 9101;
            listenAddress = "0.0.0.0";
            nutServer = "127.0.0.1";
        };
    };

    environment.etc."config/prometheus.yml" = {
        source = pkgs.replaceVars ../config/prometheus.yml {
            macMiniHost = cfg.hosts.mac-mini.ip;
        };
        mode = "644";
        user = "server";
    };

    sops.secrets."${projectName}/grafana_admin_password" = {};
    sops.templates."${projectName}.yml" = {
        content = builtins.replaceStrings
            [ "@grafanaAdminPassword@" ]
            [ config.sops.placeholder."${projectName}/grafana_admin_password" ]
            (builtins.readFile "../images/${projectName}.yml");
        mode = "0400";
        owner = "server";
    };

    systemd.services = podman.mkPodmanComposeService {
        name = projectName;
        composeFile = config.sops.templates."${projectName}.yml".path;
    };
}