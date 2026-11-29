{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.media;
    projectName = "mediaserver";
    media = "${cfg.paths.data.cold}/media";
    qbitImage = "localhost/qbittorrent-vuetorrent:latest";
    lsioEnv = { PUID = "1000"; PGID = "1000"; TZ = cfg.timezone; };
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 2000 2002 2003 2004 2005 2006 2008 2009 8080 ];

    sops.secrets."prowlarr/api_key" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."prowlarr/indexers/REDACTED_INDEXER_apikey" = {};
    sops.secrets."cross-seed/sonarr_api_key" = {};
    sops.secrets."cross-seed/sonarr_anime_api_key" = {};
    sops.secrets."cross-seed/radarr_api_key" = {};
    sops.secrets."qbit/username" = {};
    sops.secrets."qbit/password" = {};
    sops.secrets."qbit/apikey" = {};

    sops.templates."cross-seed.js" = {
        content = builtins.replaceStrings
            [
                "@sonarrApiKey@"
                "@sonarrAnimeApiKey@"
                "@radarrApiKey@"
                "@mediaHost@"
            ]
            [
                config.sops.placeholder."cross-seed/sonarr_api_key"
                config.sops.placeholder."cross-seed/sonarr_anime_api_key"
                config.sops.placeholder."cross-seed/radarr_api_key"
                "localhost"
            ]
            (builtins.readFile ../config/cross-seed.js);

        restartUnits = [ "cross-seed-config-restart.service" ];
        mode = "600";
        owner = stack.user;
    };

    sops.templates."cross-seed.env" = {
        content = ''
            QBITTORRENT_USER=${config.sops.placeholder."qbit/username"}
            QBITTORRENT_PASSWORD=${config.sops.placeholder."qbit/password"}
            PROWLARR_API_KEY=${config.sops.placeholder."prowlarr/api_key"}
        '';
        restartUnits = [ "cross-seed-config-restart.service" ];
        mode = "0600";
        owner = stack.user;
    };

    systemd.services."cross-seed-config-restart" = {
        description = "Restart cross-seed after its rendered sops config changed";
        before = [ "user@${toString stack.uid}.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
        };
        script = ''
            [ -S /run/user/${toString stack.uid}/bus ] || exit 0
            ${pkgs.systemd}/bin/systemctl --user -M ${stack.user}@ try-restart cross-seed.service || true
        '';
    };

    sops.templates."prowlarr.env" = {
        content = "PROWLARR__AUTH__APIKEY=${config.sops.placeholder."prowlarr/api_key"}\n";
        mode = "0400";
        owner = stack.user;
    };

    sops.templates."configarr.env" = {
        content = ''
            SONARR_API_KEY=${config.sops.placeholder."cross-seed/sonarr_api_key"}
            SONARR_ANIME_API_KEY=${config.sops.placeholder."cross-seed/sonarr_anime_api_key"}
            RADARR_API_KEY=${config.sops.placeholder."cross-seed/radarr_api_key"}
            PROWLARR_API_KEY=${config.sops.placeholder."prowlarr/api_key"}
            QBITTORRENT_USER=${config.sops.placeholder."qbit/username"}
            QBITTORRENT_PASSWORD=${config.sops.placeholder."qbit/password"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
            REDACTED_INDEXER_APIKEY=${config.sops.placeholder."prowlarr/indexers/REDACTED_INDEXER_apikey"}
        '';
        mode = "0400";
        owner = stack.user;
    };

    sops.templates."qbit-manage.yml" = {
        content = builtins.replaceStrings
            [ "@qbittorrentUser@" "@qbittorrentPassword@" ]
            [
                config.sops.placeholder."qbit/username"
                config.sops.placeholder."qbit/password"
            ]
            (builtins.readFile ../config/qbit-manage.yml);
        mode = "0600";
        owner = stack.user;
    };

    sops.templates."qbt_single_ep_tag.py" = {
        content = builtins.replaceStrings
            [ "@qbittorrentApiKey@" ]
            [
                config.sops.placeholder."qbit/apikey"
            ]
            (builtins.readFile ../scripts/qbt_single_ep_tag.py);
        mode = "0700";
        owner = stack.user;
    };

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.pods.${projectName} = {
        uid = stack.uid;
        podConfig = {
            PodName = projectName;
            DNS = [ "10.64.0.1" ];
            UserNS = "keep-id:uid=1000,gid=1000";
            PublishPort = [
                "2000:8096"
                "2002:5055"
                "2003:7878"
                "2004:8989"
                "2005:9898"
                "2006:6767"
                "2008:2468"
                "2009:9696"
            ];
        };
    };

    virtualisation.quadlet.builds."${projectName}-qbittorrent" = {
        uid = stack.uid;
        buildConfig = {
            ImageTag = qbitImage;
            File = "${../images/qbittorrent.Dockerfile}";
            SetWorkingDirectory = "${../images}";
        };
        serviceConfig = {
            Restart = "on-failure";
            RestartSec = 30;
        };
    };

    virtualisation.quadlet.containers = {
        qbittorrent = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "qbittorrent";
                Network = [ "host" ];
                UserNS = "keep-id:uid=1000,gid=1000";
                Image = qbitImage;
                Environment = { QBT_LEGAL_NOTICE = "confirm"; };
                StopTimeout = 120;
                Volume = [
                    "${cfg.paths.config}/qbittorrent:/config"
                    "${media}/downloads:/downloads"
                ];
            };
            unitConfig = {
                StartLimitIntervalSec = 0;
            };
            serviceConfig = {
                Restart = "always";
                TimeoutStopSec = 150;
                ExecStartPre = [
                    "${pkgs.coreutils}/bin/rm -f ${cfg.paths.config}/qbittorrent/qBittorrent/config/lockfile ${cfg.paths.config}/qbittorrent/qBittorrent/config/ipc-socket"
                ];
            };
        };

        jellyfin = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "jellyfin";
                Pod = [ "${projectName}.pod" ];
                User = "1000";
                Image = "docker.io/jellyfin/jellyfin:12.2";
                AddDevice = [ "/dev/dri:/dev/dri" ];
                PodmanArgs = [ "--tmpfs" "/cache/transcodes:rw,size=8g,mode=1777" ];
                Environment = { JELLYFIN_PublishedServerUrl = "http://localhost:8096"; };
                Volume = [
                    "${cfg.paths.config}/jellyfin:/config"
                    "${cfg.paths.cache}/jellyfin:/cache"
                    "${media}/library:/media:ro"
                ];
            };
            serviceConfig.Restart = "always";
        };

        jellyseerr = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "jellyseerr";
                Pod = [ "${projectName}.pod" ];
                Image = "docker.io/seerr/seerr:latest";
                Environment = { LOG_LEVEL = "info"; TZ = cfg.timezone; };
                Volume = [ "${cfg.paths.config}/jellyseerr:/app/config" ];
            };
            serviceConfig.Restart = "always";
        };

        prowlarr = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "prowlarr";
                Pod = [ "${projectName}.pod" ];
                Image = "lscr.io/linuxserver/prowlarr:latest";
                Environment = lsioEnv;
                EnvironmentFile = [ config.sops.templates."prowlarr.env".path ];
                Volume = [ "${cfg.paths.config}/prowlarr:/config" ];
            };
            serviceConfig.Restart = "always";
        };

        radarr = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "radarr";
                Pod = [ "${projectName}.pod" ];
                Image = "lscr.io/linuxserver/radarr:latest";
                Environment = lsioEnv;
                Volume = [
                    "${cfg.paths.config}/radarr:/config"
                    "${media}:/data"
                ];
            };
            serviceConfig.Restart = "always";
        };

        sonarr = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "sonarr";
                Pod = [ "${projectName}.pod" ];
                Image = "lscr.io/linuxserver/sonarr:latest";
                Environment = lsioEnv;
                Volume = [
                    "${cfg.paths.config}/sonarr:/config"
                    "${media}:/data"
                ];
            };
            serviceConfig.Restart = "always";
        };

        sonarr-anime = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "sonarr-anime";
                Pod = [ "${projectName}.pod" ];
                Image = "lscr.io/linuxserver/sonarr:latest";
                Environment = lsioEnv;
                Volume = [
                    "${cfg.paths.config}/sonarr-anime:/config"
                    "${media}:/data"
                ];
            };
            serviceConfig.Restart = "always";
        };

        bazarr = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "bazarr";
                Pod = [ "${projectName}.pod" ];
                Image = "lscr.io/linuxserver/bazarr:latest";
                Environment = lsioEnv;
                Volume = [
                    "${cfg.paths.config}/bazarr:/config"
                    "${media}:/data"
                ];
            };
            serviceConfig.Restart = "always";
        };

        cross-seed = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "cross-seed";
                Pod = [ "${projectName}.pod" ];
                Image = "docker.io/crossseed/cross-seed:latest";
                Exec = "daemon";
                EnvironmentFile = [ config.sops.templates."cross-seed.env".path ];
                Volume = [
                    "${cfg.paths.config}/cross-seed:/config"
                    "${config.sops.templates."cross-seed.js".path}:/config/config.js:ro"
                    "${cfg.paths.config}/qbittorrent/qBittorrent/data/BT_backup:/torrents:ro"
                    "${media}/downloads:/downloads"
                ];
            };
            serviceConfig.Restart = "always";
        };

        qbit-manage = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "qbit-manage";
                Pod = [ "${projectName}.pod" ];
                User = "1000";
                Image = "ghcr.io/stuffanthings/qbit_manage:latest";
                Environment = {
                    TZ = cfg.timezone;
                    QBT_RUN = "false";
                    QBT_SCHEDULE = "1440";
                    QBT_CONFIG_DIR = "/config";
                    QBT_LOG_LEVEL = "INFO";
                    QBT_SKIP_CLEANUP = "true";
                };
                Volume = [
                    "${cfg.paths.config}/qbit-manage:/config"
                    "${config.sops.templates."qbit-manage.yml".path}:/config/config.yml"
                    "${media}/downloads:/downloads"
                ];
            };
            serviceConfig.Restart = "always";
        };

        configarr = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "configarr";
                Network = [ "host" ];
                Image = "ghcr.io/raydak-labs/configarr:latest";
                Environment = { TZ = cfg.timezone; };
                EnvironmentFile = [ config.sops.templates."configarr.env".path ];
                Volume = [
                    "${../config/configarr.yml}:/app/config/config.yml:ro"
                    "${../config/configarr-templates}:/app/templates:ro"
                    "${cfg.paths.config}/configarr:/app/repositories"
                ];
            };
            serviceConfig = {
                Restart = "on-failure";
                RestartSec = "30s";
            };
        };
    };

    systemd.services.qbt-single-ep-tag = {
        description = "Tag single-episode torrents in qBittorrent";
        after = [ "network.target" ];
        path = [ pkgs.uv pkgs.python3 ];
        serviceConfig = {
            Type = "oneshot";
            User = stack.user;
            ExecStart = "${pkgs.uv}/bin/uv run --with requests --no-project ${config.sops.templates."qbt_single_ep_tag.py".path}";
            Restart = "on-failure";
            RestartSec = "30s";
        };
    };

    systemd.timers.qbt-single-ep-tag = {
        description = "Periodically tag single-episode torrents";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "hourly";
            Persistent = true;
        };
    };
}
