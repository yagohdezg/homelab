{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.cv;
    svc = cfg.services.cv;
    projectName = "cv";

    port = svc.port;

    dataDir = "${cfg.paths.data.hot}/${projectName}";
    dbDir = "${dataDir}/db";
    uploadsDir = "${dataDir}/uploads";

    makeDirs = [
        "${pkgs.coreutils}/bin/install -d -m 0755 ${dbDir}"
        "${pkgs.coreutils}/bin/install -d -m 0700 ${uploadsDir}"
    ];
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    systemd.tmpfiles.rules = [
        "d ${dataDir} 0700 ${stack.user} ${stack.user} -"
    ];

    sops.secrets."${projectName}/postgres_password" = {};
    sops.secrets."${projectName}/auth_secret" = {};
    sops.secrets."${projectName}/encryption_secret" = {};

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
                Image = "ghcr.io/reactive-resume/reactive-resume:nightly-20261218071804";
                UserNS = "keep-id:uid=1000,gid=1000";
                PublishPort = [ "${toString port}:3000" ];
                Environment = {
                    TZ = cfg.timezone;
                    APP_URL = "https://cv.${cfg.dns}";
                    STORAGE_BACKEND = "local";
                    LOCAL_STORAGE_PATH = "/app/data";
                    FLAG_DISABLE_SIGNUPS = lib.boolToString svc.disableSignups;
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${uploadsDir}:/app/data" ];
            };
            unitConfig = {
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
