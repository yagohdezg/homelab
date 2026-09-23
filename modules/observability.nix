{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    projectName = "observability";
    podmanExporter = pkgs.callPackage ../lib/podman-exporter.nix { };
in {
    # 3030 = Grafana (3000 collides with nextcloud); 9090 prometheus; 9100/9101/9256/9633 exporters
    networking.firewall.allowedTCPPorts = [ 3030 9090 9100 9101 9256 9882 9633 ];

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
        # Per-cgroup CPU/RAM, grouped by systemd unit (covers system + quadlet
        # user units). groupname is the raw cgroup path; Prometheus relabels it.
        process = {
            enable = true;
            port = 9256;
            listenAddress = "0.0.0.0";
            settings.process_names = [
                { name = "{{.Cgroups}}"; cmdline = [ ".+" ]; }
            ];
        };

        # SMART health/temperature per disk (autodiscovers sda/sdb/... + nvme).
        # The module grants the needed caps and sets up the NVMe udev ACL.
        smartctl = {
            enable = true;
            listenAddress = "0.0.0.0";
            maxInterval = "60s";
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
    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [ "@grafanaAdminPassword@" ]
            [ config.sops.placeholder."${projectName}/grafana_admin_password" ]
            ''
                GF_SECURITY_ADMIN_PASSWORD=@grafanaAdminPassword@
            '';
        mode = "0400";
        owner = "server";
    };

    virtualisation.quadlet.enable = true;

    virtualisation.quadlet.containers = {
        prometheus = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "prometheus";
                Network = [ "host" ];
                Image = "docker.io/prom/prometheus:latest";
                Exec = "--config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/prometheus --storage.tsdb.retention.time=${cfg.services.observability.retention}";
                Volume = [
                    "/etc/${config.environment.etc."config/prometheus.yml".target}:/etc/prometheus/prometheus.yml"
                    "${cfg.paths.data.hot}/prometheus:/prometheus:U"
                ];
            };
            serviceConfig.Restart = "always";
        };

        grafana = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "grafana";
                Network = [ "host" ];
                Image = "docker.io/grafana/grafana:latest";
                Environment = {
                    GF_SECURITY_ADMIN_USER = "admin";
                    GF_SERVER_HTTP_PORT = "3030";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${cfg.paths.data.hot}/grafana:/var/lib/grafana:U" ];
            };
            unitConfig = {
                Wants = [ "prometheus.service" ];
                After = [ "prometheus.service" ];
            };
            serviceConfig.Restart = "always";
        };
    };
}