{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.photos;
    projectName = "immich";

    # Rootless podman won't create nested parents of bind-mount sources, so the
    # per-service directories have to exist before the units start.
    dirs = [
        "${cfg.paths.data.hot}/immich/db"
        "${cfg.paths.cache}/immich/model-cache"
        "${cfg.paths.data.cold}/immich"
    ];

    dns = "10.64.0.1";
in {
    # 2283 = Immich web/API (proxied by nginx as photos.${cfg.dns})
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 2283 ];

    systemd.tmpfiles.rules =
        map (dir: "d ${dir} 0755 ${stack.user} ${stack.user} -") dirs
        # The consistent Postgres dump is owner-only (it contains the full
        # database).
        ++ [
            "d ${cfg.paths.data.hot}/immich/dumps 0700 ${stack.user} ${stack.user} -"
        ];

    sops.secrets."${projectName}/postgres_password" = {};

    # Restore-side secret for the offsite backup: the restic repo password.
    sops.secrets."${projectName}/restic_password" = {
        owner = stack.user;
        mode = "0400";
    };

    # rclone remote for the offsite gdrive repository. sops-nix sets one owner
    # per rendered file, so render a per-domain copy; restic points
    # RCLONE_CONFIG at it because rclone defaults to $HOME/.config/rclone,
    # which moved with the service-user migration.
    sops.secrets."rclone/gdrive_nextcloud" = {};
    sops.templates."rclone-${stack.user}.conf" = {
        content = config.sops.placeholder."rclone/gdrive_nextcloud";
        mode = "0400";
        owner = stack.user;
    };

    # Only the DB password is secret; everything else is plain unit config.
    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [ "@postgresPassword@" ]
            [ config.sops.placeholder."${projectName}/postgres_password" ]
            ''
                POSTGRES_PASSWORD=@postgresPassword@
                DB_PASSWORD=@postgresPassword@
            '';
        mode = "0400";
        owner = stack.user;
    };

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks.${projectName} = { uid = stack.uid; };

    virtualisation.quadlet.containers = {
        # VectorChord-enabled Postgres image required by Immich.
        "${projectName}-db" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-db";
                Network = [ "${projectName}.network" ];
                # keep the compose service name resolvable (Immich defaults to "database")
                NetworkAlias = [ "database" ];
                Image = "ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0";
                Environment = {
                    POSTGRES_USER = "immich";
                    POSTGRES_DB = "immich";
                    POSTGRES_INITDB_ARGS = "--data-checksums";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                ShmSize = "128mb";
                Volume = [ "${cfg.paths.data.hot}/immich/db:/var/lib/postgresql/data" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-redis" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-redis";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "redis" ];
                Image = "docker.io/valkey/valkey:9";
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-machine-learning" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-machine-learning";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "immich-machine-learning" ];
                Image = "ghcr.io/immich-app/immich-machine-learning:release";
                PodmanArgs = [ "--cpus=2" ];
                Memory = "2g";
                DNS = dns;
                Environment = { TZ = cfg.timezone; };
                Volume = [ "${cfg.paths.cache}/immich/model-cache:/cache" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-server" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-server";
                Network = [ "${projectName}.network" ];
                Image = "ghcr.io/immich-app/immich-server:release";
                Memory = "6g";
                DNS = dns;
                Environment = {
                    TZ = cfg.timezone;
                    DB_HOSTNAME = "database";
                    DB_USERNAME = "immich";
                    DB_DATABASE_NAME = "immich";
                    REDIS_HOSTNAME = "redis";
                    IMMICH_MACHINE_LEARNING_URL = "http://immich-machine-learning:3003";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                PublishPort = [ "2283:2283" ];
                Volume = [ "${cfg.paths.data.cold}/immich:/data" ];
            };
            unitConfig = {
                Requires = [ "${projectName}-db.service" "${projectName}-redis.service" "${projectName}-machine-learning.service" ];
                After = [ "${projectName}-db.service" "${projectName}-redis.service" "${projectName}-machine-learning.service" ];
            };
            serviceConfig.Restart = "always";
        };
    };

    # Node/V8 never returns its heap high-water mark, so recycle nightly. A
    # system unit: a `systemd.user` unit would run for every user.
    systemd.services."${projectName}-server-restart" = {
        description = "Restart the Immich server container";
        serviceConfig = {
            Type = "oneshot";
            User = stack.user;
            Environment = "XDG_RUNTIME_DIR=/run/user/${toString stack.uid}";
            ExecStart = "${config.systemd.package}/bin/systemctl --user restart ${projectName}-server.service";
        };
    };

    systemd.timers."${projectName}-server-restart" = {
        description = "Daily restart of the Immich server container";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "*-*-* 04:00:00";
            Persistent = true;
        };
    };

    services.restic.backups.${projectName} = {
        user = stack.user;
        repository = "rclone:gdrive-nextcloud:/immich";
        passwordFile = config.sops.secrets."${projectName}/restic_password".path;
        # No `initialize`: the repository exists, and with it a transient DNS
        # failure is misread as a missing repo and followed by a bogus `restic
        # init` ("config file already exists") that hides the real error.

        paths = [
            "${cfg.paths.data.cold}/immich"
            "${cfg.paths.data.hot}/immich/dumps"
        ];

        backupPrepareCommand = ''
            set -euo pipefail
            export XDG_RUNTIME_DIR=/run/user/${toString stack.uid}
            ${config.virtualisation.podman.package}/bin/podman exec ${projectName}-db \
                pg_dumpall --clean --if-exists --username=immich \
                > ${cfg.paths.data.hot}/immich/dumps/immich-db.sql
        '';

        backupCleanupCommand = ''
            rm -f ${cfg.paths.data.hot}/immich/dumps/immich-db.sql
        '';

        pruneOpts = [
            "--keep-daily ${toString cfg.backup.immich.retention.daily}"
            "--keep-weekly ${toString cfg.backup.immich.retention.weekly}"
            "--keep-monthly ${toString cfg.backup.immich.retention.monthly}"
        ];

        checkOpts = [ "--with-cache" ];

        timerConfig = null;
    };

    # rclone defaults to $HOME/.config/rclone/rclone.conf; the service-user
    # migration moved the home, so point both units at the rendered config.
    systemd.services."restic-backups-${projectName}".environment.RCLONE_CONFIG =
        config.sops.templates."rclone-${stack.user}.conf".path;

    systemd.services."restic-verify-immich" = {
        description = "Rotating payload verification of the immich restic repository";
        environment = {
            HOME = toString config.users.users.${stack.user}.home;
            RESTIC_REPOSITORY = config.services.restic.backups.${projectName}.repository;
            RESTIC_PASSWORD_FILE = toString config.services.restic.backups.${projectName}.passwordFile;
            RCLONE_CONFIG = config.sops.templates."rclone-${stack.user}.conf".path;
        };
        serviceConfig = {
            Type = "oneshot";
            User = stack.user;
        };
        script = ''
            t=$(date -d "$(date +%Y-%m-01) +1 month -1 day" +%-d)
            n=$(date +%-d)
            exec ${pkgs.restic}/bin/restic check --with-cache \
                --read-data-subset="$n/$t" --limit-download 10000 --retry-lock 30m
        '';
    };

    systemd.services."restic-pipeline-immich" = {
        description = "Nightly immich restic pipeline: backup, then payload verify";
        serviceConfig = {
            Type = "oneshot";
        };
        script = ''
            # The backup traverses the Mullvad tunnel, and a reconnect resets
            # DNS for a moment; retry a few times instead of losing the night's
            # snapshot. Verify only after a successful backup: verifying an
            # unchanged repo costs ~1 h of offsite reads for nothing.
            rc=1
            for attempt in 1 2 3; do
                if ${config.systemd.package}/bin/systemctl start restic-backups-immich.service; then
                    rc=0
                    break
                fi
                if [ "$attempt" -lt 3 ]; then
                    sleep 300
                fi
            done
            if [ "$rc" -eq 0 ]; then
                ${config.systemd.package}/bin/systemctl start restic-verify-immich.service || rc=$?
            fi
            exit "$rc"
        '';
    };

    systemd.timers."restic-pipeline-immich" = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "*-*-* 01:00:00";
            Persistent = true;
        };
    };
}
