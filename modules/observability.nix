{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    stack = cfg.stacks.obs;
    projectName = "observability";
    podmanExporter = pkgs.callPackage ../lib/podman-exporter.nix { };
    # Rendered rather than mounted raw so Grafana's scrape interval cannot drift
    # from Prometheus's; a mismatch skews rate()/$__rate_interval in panels.
    grafanaDatasource = pkgs.replaceVars ../config/grafana/provisioning/datasources/prometheus.yaml {
        scrapeInterval = cfg.services.prometheus.scrapeInterval;
    };
in {
    # 3030 = Grafana (3000 collides with nextcloud), reachable only over the
    # wg-hub tunnel. Prometheus + all exporters are scraped over loopback and
    # never need to be exposed.
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 3030 ];

    # One exporter per domain: each has its own rootless socket and one
    # exporter talks to one endpoint. Ports match config/prometheus.yml.
    systemd.services = lib.listToAttrs (
        lib.map
            (u: lib.nameValuePair "prometheus-podman-exporter-${u.user}" {
                description = "Prometheus Podman Exporter (${u.user})";
                wantedBy = [ "multi-user.target" ];
                after = [ "user@${toString u.uid}.service" ];
                wants = [ "user@${toString u.uid}.service" ];
                serviceConfig = {
                    Type = "simple";
                    User = u.user;
                    Environment = [
                        "CONTAINER_HOST=unix:///run/user/${toString u.uid}/podman/podman.sock"
                        "XDG_RUNTIME_DIR=/run/user/${toString u.uid}"
                    ];
                    ExecStart = "${podmanExporter}/bin/prometheus-podman-exporter --web.listen-address 127.0.0.1:${toString u.exporterPort} --collector.enable-all --collector.enhance-metrics --collector.store_labels";
                    Restart = "on-failure";
                };
            })
            # `ai` first, so it keeps port 9882 (see config/prometheus.yml).
            ([ { user = cfg.aiUser; uid = cfg.aiUid; exporterPort = 9882; } ] ++ lib.attrValues cfg.stacks)
    );

    services.prometheus.exporters = {
        node = {
            enable = true;
            port = 9100;
            listenAddress = "127.0.0.1";
            enabledCollectors = [ "systemd" "netdev" "filesystem" "cpu" "meminfo" ];
        };

        nut = {
            enable = true;
            port = 9101;
            listenAddress = "127.0.0.1";
            nutServer = "127.0.0.1";
        };
        # Per-cgroup CPU/RAM, grouped by systemd unit (covers system + quadlet
        # user units). groupname is the raw cgroup path; Prometheus relabels it.
        process = {
            enable = true;
            port = 9256;
            listenAddress = "127.0.0.1";
            settings.process_names = [
                { name = "{{.Cgroups}}"; cmdline = [ ".+" ]; }
            ];
        };

        # SMART health/temperature per disk (autodiscovers sda/sdb/... + nvme).
        # The module grants the needed caps and sets up the NVMe udev ACL.
        smartctl = {
            enable = true;
            listenAddress = "127.0.0.1";
            maxInterval = "60s";
        };
    };

    environment.etc."config/prometheus.yml" = {
        source = pkgs.replaceVars ../config/prometheus.yml {
            macMiniHost = cfg.wireguard.macMiniAddress;
            scrapeInterval = cfg.services.prometheus.scrapeInterval;
            scrapeTimeout = cfg.services.prometheus.scrapeTimeout;
            evaluationInterval = cfg.services.prometheus.evaluationInterval;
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
        owner = stack.user;
    };

    virtualisation.quadlet.enable = true;

    virtualisation.quadlet.containers = {
        prometheus = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "prometheus";
                Network = [ "host" ];
                Image = "docker.io/prom/prometheus:latest";
                Exec = "--config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/prometheus --web.listen-address=127.0.0.1:9090 --storage.tsdb.retention.time=${cfg.services.observability.retention}";
                Volume = [
                    "/etc/${config.environment.etc."config/prometheus.yml".target}:/etc/prometheus/prometheus.yml"
                    "${cfg.paths.data.hot}/prometheus:/prometheus:U"
                ];
            };
            serviceConfig.Restart = "always";
        };

        grafana = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "grafana";
                Network = [ "host" ];
                Image = "docker.io/grafana/grafana:latest";
                Environment = {
                    GF_SECURITY_ADMIN_USER = "admin";
                    GF_SERVER_HTTP_PORT = "3030";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [
                    "${cfg.paths.data.hot}/grafana:/var/lib/grafana:U"
                    # Provisioning tree from config/grafana/, mounted per entry
                    # (the datasource is a rendered file, so the directories are
                    # mounted separately instead of the shared parent).
                    "${grafanaDatasource}:/etc/grafana/provisioning/datasources/prometheus.yaml:ro"
                    "${../config/grafana/provisioning/dashboards}:/etc/grafana/provisioning/dashboards:ro"
                    "${../config/grafana/provisioning/alerting}:/etc/grafana/provisioning/alerting:ro"
                    "${../config/grafana/dashboards}:/etc/grafana/dashboards:ro"
                ];
            };
            unitConfig = {
                Wants = [ "prometheus.service" ];
                After = [ "prometheus.service" ];
            };
            serviceConfig.Restart = "always";
        };
    };
}