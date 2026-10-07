{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.cv;
    svc = cfg.services.cv;
    projectName = "cv";

    # nginx on the mac-mini proxies cv.${cfg.dns} here over the WireGuard hub
    # (see modules/site.nix).
    port = svc.port;

    # Both containers keep their state on the host so the domain owns its data
    # and a plain copy of two directories is a full backup.
    dataDir = "${cfg.paths.data.hot}/${projectName}";
    dbDir = "${dataDir}/db";
    uploadsDir = "${dataDir}/uploads";

    # Runs in the domain's user manager before podman, which is why it can
    # create these directories but not the ${dataDir} parent above them. The
    # cluster directory must stay traversable: PostgreSQL 18 starts as root,
    # chowns the cluster, then re-executes as uid 999 and walks in from the
    # mount point, which 0700 blocks ("mkdir: cannot create directory
    # '/var/lib/postgresql': Permission denied").
    makeDirs = [
        "${pkgs.coreutils}/bin/install -d -m 0755 ${dbDir}"
        "${pkgs.coreutils}/bin/install -d -m 0700 ${uploadsDir}"
    ];
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    # tmpfiles only creates the top directory: for anything nested below it,
    # systemd-tmpfiles refuses the entry with "Detected unsafe path transition"
    # (/var/lib/podman/data belongs to server, the domain directory to svc-cv),
    # so the containers create their own subdirectories as the domain user.
    systemd.tmpfiles.rules = [
        "d ${dataDir} 0700 ${stack.user} ${stack.user} -"
    ];

    sops.secrets."${projectName}/postgres_password" = {};
    sops.secrets."${projectName}/auth_secret" = {};
    sops.secrets."${projectName}/encryption_secret" = {};

    # AUTH_SECRET signs sessions (changing it signs everyone out), and
    # ENCRYPTION_SECRET lets people store their own AI keys. The database
    # password has to be rendered here, not passed as plain unit config,
    # because DATABASE_URL embeds it; keep it hex so it needs no URL-encoding.
    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [ "@authSecret@" "@encryptionSecret@" "@postgresPassword@" ]
            [
                config.sops.placeholder."${projectName}/auth_secret"
                config.sops.placeholder."${projectName}/encryption_secret"
                config.sops.placeholder."${projectName}/postgres_password"
            ]
            ''
                POSTGRES_PASSWORD=@postgresPassword@
                DATABASE_URL=postgresql://cv:@postgresPassword@@${projectName}-db:5432/cv
                AUTH_SECRET=@authSecret@
                ENCRYPTION_SECRET=@encryptionSecret@
            '';
        mode = "0400";
        owner = stack.user;
    };

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks.${projectName} = { uid = stack.uid; };

    virtualisation.quadlet.containers = {
        "${projectName}-db" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-db";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "${projectName}-db" ];
                Image = "docker.io/library/postgres:18";
                Environment = {
                    TZ = cfg.timezone;
                    POSTGRES_USER = "cv";
                    POSTGRES_DB = "cv";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                # PostgreSQL 18 keeps its cluster below /var/lib/postgresql.
                Volume = [ "${dbDir}:/var/lib/postgresql" ];
            };
            serviceConfig = {
                Restart = "always";
                ExecStartPre = makeDirs;
            };
        };

        ${projectName} = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = projectName;
                Network = [ "${projectName}.network" ];
                Image = "ghcr.io/reactive-resume/reactive-resume:v6";
                # The image runs as the `node` user (uid 1000); pin that uid to
                # the domain user so the bind-mounted upload folder stays
                # writable and owned by svc-cv on the host.
                UserNS = "keep-id:uid=1000,gid=1000";
                PublishPort = [ "${toString port}:3000" ];
                Environment = {
                    TZ = cfg.timezone;
                    # Must match the browser's address exactly, or sign-in
                    # redirects and session cookies break.
                    APP_URL = "https://cv.${cfg.dns}";
                    STORAGE_BACKEND = "local";
                    LOCAL_STORAGE_PATH = "/app/data";
                    FLAG_DISABLE_SIGNUPS = lib.boolToString svc.disableSignups;
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${uploadsDir}:/app/data" ];
            };
            unitConfig = {
                # The app applies its own migrations at startup and restarts
                # until the database answers.
                Requires = [ "${projectName}-db.service" ];
                After = [ "${projectName}-db.service" ];
            };
            serviceConfig = {
                Restart = "always";
                ExecStartPre = makeDirs;
            };
        };
    };
}
