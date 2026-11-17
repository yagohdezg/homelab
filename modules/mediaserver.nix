{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.media;
    projectName = "mediaserver";
    media = "${cfg.paths.data.cold}/media";
    qbitImage = "localhost/qbittorrent-vuetorrent:latest";
    lsioEnv = { PUID = "1000"; PGID = "1000"; TZ = cfg.timezone; };
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 2000 2002 8080 ] ++ (pkgs.lib.range 2003 2009);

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

    # Injected as env vars: config/cross-seed.js percent-encodes the client
    # credentials into the URL (sops placeholders cannot transform values, and
    # cross-seed parses the client URL with `new URL()`) and uses the Prowlarr
    # key to read the indexer list from the Prowlarr API at startup.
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

    # cross-seed reads config.js and its env file only at start, and sops-nix
    # replaces rendered files by rename, so a running container never sees a new
    # config. sops-nix restarts this unit when either file changes; this unit
    # restarts cross-seed in the svc-media user manager that quadlet-nix uses.
    systemd.services."cross-seed-config-restart" = {
        description = "Restart cross-seed after its rendered sops config changed";
        # runs before the user manager (nothing to restart yet); `-` tolerates
        # the manager not being up, and RemainAfterExit keeps the unit active so
        # sops-nix can restart it later
        before = [ "user@${toString stack.uid}.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "-${pkgs.systemd}/bin/systemctl --user -M ${stack.user}@ try-restart cross-seed.service";
        };
    };

    # Prowlarr pins its API key via env override (overrides config.xml).
    sops.templates."prowlarr.env" = {
        content = "PROWLARR__AUTH__APIKEY=${config.sops.placeholder."prowlarr/api_key"}\n";
        mode = "0400";
        owner = stack.user;
    };

    # Configarr secrets, consumed via the `!env` tag in config/configarr.yml.
    # Adding a tracker = one line here + one entry in the YAML.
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

    # qbit_manage config: hardlink-aware cleanup of upgraded ("old") torrents.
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

    # Tags single-episode torrents so season packs can be searched for later.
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
            # Host resolv.conf points at systemd-resolved's 127.0.0.53, which is
            # not reachable from inside the container netns. Use Mullvad's
            # in-tunnel resolver (same as immich and the AI stack).
            DNS = [ "10.64.0.1" ];
            # Pin uid/gid 1000 to the domain user, or the images' user 1000
            # lands on a subuid and owns nothing.
            UserNS = "keep-id:uid=1000,gid=1000";
            PublishPort = [
                "2000:8096"  # jellyfin
                "2002:5055"  # jellyseerr
                "2003:7878"  # radarr
                "2004:8989"  # sonarr
                "2005:9898"  # sonarr-anime
                "2006:6767"  # bazarr
                "2007:9117"  # jackett
                "2008:2468"  # cross-seed
                "2009:9696"  # prowlarr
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
        # The build needs DNS and a registry. At boot it can fire before the link
        # is up (2026-10-04: "lookup registry-1.docker.io: no such host"), and a
        # oneshot build would stay failed forever, taking the container with it.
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
                # The image comes from the local build above; until it exists the
                # container fails immediately. Retry forever instead of hitting
                # systemd's start limit and staying dead (broke on 2026-10-04).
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

        jackett = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "jackett";
                Pod = [ "${projectName}.pod" ];
                Image = "lscr.io/linuxserver/jackett:latest";
                Environment = lsioEnv;
                Volume = [
                    "${cfg.paths.config}/jackett:/config"
                    "${media}/downloads:/downloads"
                ];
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
                    QBT_SCHEDULE = "1440";  # minutes => daily
                    QBT_CONFIG_DIR = "/config";
                    QBT_LOG_LEVEL = "INFO";
                    QBT_SKIP_CLEANUP = "true";
                };
                Volume = [
                    "${cfg.paths.config}/qbit-manage:/config"
                    # Writable: qbit-manage rewrites config.yml to persist new
                    # defaults on version upgrades. The source is the sops
                    # template in /run (tmpfs), re-rendered on every activation,
                    # so nothing persists on disk.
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
