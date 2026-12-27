{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    stack = cfg.stacks.obs;
    projectName = "observability";
    textfileDir = "/var/lib/prometheus-node-exporter-textfile";
    podmanExporter = pkgs.callPackage ../lib/podman-exporter.nix { };
    grafanaDatasource = pkgs.replaceVars ../config/grafana/provisioning/datasources/prometheus.yaml {
        scrapeInterval = cfg.services.prometheus.scrapeInterval;
    };
    grafanaDashboardsDir = "/run/user/${toString stack.uid}/grafana-dashboards";
    syncGrafanaDashboards = pkgs.writeShellScript "sync-grafana-dashboards" ''
        set -euo pipefail
        ${pkgs.coreutils}/bin/mkdir -p "${grafanaDashboardsDir}"
        ${pkgs.coreutils}/bin/chmod 0755 "${grafanaDashboardsDir}"
        ${pkgs.coreutils}/bin/rm -f "${grafanaDashboardsDir}"/*.json
        ${pkgs.coreutils}/bin/install -m 0644 ${../config/grafana/dashboards}/*.json "${grafanaDashboardsDir}/"
        ${pkgs.coreutils}/bin/touch "${grafanaDashboardsDir}"/*.json
    '';
    fail2banMetrics = pkgs.writeShellApplication {
        name = "fail2ban-metrics";
        runtimeInputs = [ pkgs.fail2ban pkgs.gnused pkgs.findutils pkgs.coreutils ];
        text = builtins.readFile ../scripts/fail2ban-metrics.sh;
    };
    backupMetrics = pkgs.writeShellApplication {
        name = "backup-metrics";
        runtimeInputs = [ pkgs.coreutils pkgs.gawk ];
        text = builtins.readFile ../scripts/backup-metrics.sh;
    };
    blackboxConfig = pkgs.writeText "blackbox.yml" ''
        modules:
          http_2xx:
            prober: http
            timeout: 10s
            http:
              preferred_ip_protocol: ip4
              follow_redirects: true
              valid_status_codes: [200, 204, 301, 302, 303, 307, 308, 401, 403]
    '';
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 3030 ];

    systemd.tmpfiles.rules = [
        "d ${textfileDir} 0755 root root -"
    ];

    systemd.services = (lib.listToAttrs (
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
            ([ { user = cfg.aiUser; uid = cfg.aiUid; exporterPort = 9882; } ] ++ lib.attrValues cfg.stacks)
    )) // {
        prometheus-intel-gpu-exporter = {
            description = "Prometheus Intel iGPU Exporter";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" ];
            path = [ pkgs.intel-gpu-tools ];
            environment = {
                BIND = "127.0.0.1";
                PORT = "9116";
                INTERVAL_MS = "2000";
            };
            serviceConfig = {
                Type = "simple";
                ExecStart = "${pkgs.python3}/bin/python3 ${../scripts/intel-gpu-exporter.py}";
                Restart = "on-failure";
                RestartSec = 5;
                PrivateTmp = true;
                ProtectHome = true;
                ProtectSystem = "strict";
                NoNewPrivileges = true;
                CapabilityBoundingSet = [ "CAP_PERFMON" "CAP_SYS_ADMIN" ];
            };
        };

        fail2ban-metrics = {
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

        "restic-backups-nextcloud".serviceConfig = {
            ReadWritePaths = [ textfileDir ];
            ExecStopPost = [ "+${backupMetrics}/bin/backup-metrics nextcloud" ];
        };
        "restic-backups-immich".serviceConfig = {
            ReadWritePaths = [ textfileDir ];
            ExecStopPost = [ "+${backupMetrics}/bin/backup-metrics immich" ];
        };
        "restic-backups-apps".serviceConfig = {
            ReadWritePaths = [ textfileDir ];
            ExecStopPost = [ "+${backupMetrics}/bin/backup-metrics apps" ];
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
            listenAddress = "127.0.0.1";
            enabledCollectors = [ "systemd" "netdev" "filesystem" "cpu" "meminfo" "textfile" ];
            extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];
        };

        blackbox = {
            enable = true;
            port = 9115;
            listenAddress = "127.0.0.1";
            configFile = blackboxConfig;
        };

        nut = {
            enable = true;
            port = 9101;
            listenAddress = "127.0.0.1";
            nutServer = "127.0.0.1";
        };
        process = {
            enable = true;
            port = 9256;
            listenAddress = "127.0.0.1";
            settings.process_names = [
                { name = "{{.Cgroups}}"; cmdline = [ ".+" ]; }
            ];
        };

        smartctl = {
            enable = true;
            listenAddress = "127.0.0.1";
            maxInterval = "60s";
        };
    };

    environment.etc."config/prometheus.yml" = {
        source = pkgs.replaceVars ../config/prometheus.yml {
            macMiniHost = cfg.wireguard.macMiniAddress;
            siteDns = cfg.dns;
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
                    "${grafanaDatasource}:/etc/grafana/provisioning/datasources/prometheus.yaml:ro"
                    "${../config/grafana/provisioning/dashboards}:/etc/grafana/provisioning/dashboards:ro"
                    "${../config/grafana/provisioning/alerting}:/etc/grafana/provisioning/alerting:ro"
                    "${grafanaDashboardsDir}:/etc/grafana/dashboards:ro"
                ];
            };
            unitConfig = {
                Wants = [ "prometheus.service" ];
                After = [ "prometheus.service" ];
            };
            serviceConfig = {
                Restart = "always";
                ExecStartPre = [ "${syncGrafanaDashboards}" ];
            };
        };
    };
}
