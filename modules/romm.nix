{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.romm;
    svc = cfg.services.romm;
    projectName = "romm";

    port = svc.port;

    dataDir = "${cfg.paths.data.hot}/${projectName}";
    dbDir = "${dataDir}/db";
    resourcesDir = "${dataDir}/resources";
    redisDir = "${dataDir}/redis";
    assetsDir = "${dataDir}/assets";
    configDir = "${dataDir}/config";
    libraryDir = "${cfg.paths.data.cold}/roms";

    makeDirs = [
        "${pkgs.coreutils}/bin/install -d -m 0755 ${dbDir}"
        "${pkgs.coreutils}/bin/install -d -m 0755 ${resourcesDir}"
        "${pkgs.coreutils}/bin/install -d -m 0755 ${redisDir}"
        "${pkgs.coreutils}/bin/install -d -m 0755 ${assetsDir}"
        "${pkgs.coreutils}/bin/install -d -m 0755 ${configDir}"
    ];
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    systemd.tmpfiles.rules = [
        "d ${dataDir} 0700 ${stack.user} ${stack.user} -"
        "d ${libraryDir} 0755 ${stack.user} ${stack.user} -"
        "d ${libraryDir}/roms 0755 ${stack.user} ${stack.user} -"
        "d ${libraryDir}/bios 0755 ${stack.user} ${stack.user} -"
    ];

    sops.secrets."${projectName}/auth_secret_key" = {};
    sops.secrets."${projectName}/mariadb_root_password" = {};
    sops.secrets."${projectName}/mariadb_password" = {};

    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [ "@authSecretKey@" "@mariadbRootPassword@" "@mariadbPassword@" ]
            [
                config.sops.placeholder."${projectName}/auth_secret_key"
                config.sops.placeholder."${projectName}/mariadb_root_password"
                config.sops.placeholder."${projectName}/mariadb_password"
            ]
            ''
                ROMM_AUTH_SECRET_KEY=@authSecretKey@
                MARIADB_ROOT_PASSWORD=@mariadbRootPassword@
                MARIADB_PASSWORD=@mariadbPassword@
                DB_PASSWD=@mariadbPassword@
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
                Image = "docker.io/library/mariadb:11";
                Environment = {
                    TZ = cfg.timezone;
                    MARIADB_DATABASE = "romm";
                    MARIADB_USER = "romm-user";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${dbDir}:/var/lib/mysql" ];
                HealthCmd = "healthcheck.sh --connect --innodb_initialized";
                HealthStartPeriod = "30s";
                HealthInterval = "10s";
                HealthTimeout = "5s";
                HealthRetries = 5;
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
                Image = "docker.io/rommapp/romm:latest";
                PublishPort = [ "${toString port}:8080" ];
                Environment = {
                    TZ = cfg.timezone;
                    DB_HOST = "${projectName}-db";
                    DB_PORT = "3306";
                    DB_NAME = "romm";
                    DB_USER = "romm-user";
                    HASHEOUS_API_ENABLED = "true";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [
                    "${resourcesDir}:/romm/resources"
                    "${redisDir}:/redis-data"
                    "${libraryDir}:/romm/library"
                    "${assetsDir}:/romm/assets"
                    "${configDir}:/romm/config"
                ];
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
