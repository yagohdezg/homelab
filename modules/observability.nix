{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    podmanExporter = pkgs.callPackage ./podman-exporter.nix { };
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
        source = pkgs.replaceVars ../../config/prometheus.yml {
            macMiniHost = cfg.hosts.mac-mini.ip;
        };
        mode = "644";
        user = "server";
    };

    sops.secrets."observability/grafana_admin_password" = {};
    sops.templates."observability-compose.yml" = {
        content = builtins.replaceStrings
            [ "@grafanaAdminPassword@" ]
            [ config.sops.placeholder."observability/grafana_admin_password" ]
            (builtins.readFile ../../images/observability.yml);
        mode = "0400";
        owner = "server";
    };

    systemd.services.observability = {
        enable = true;
        description = "Observability docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "${pkgs.podman}/bin/podman compose --project-name observability -f ${config.sops.templates."observability-compose.yml".path} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --project-name observability -f ${config.sops.templates."observability-compose.yml".path} down";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };
}