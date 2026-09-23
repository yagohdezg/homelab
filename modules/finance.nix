{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    projectName = "finance";
    railsEnv = {
        POSTGRES_USER = "sure_user";
        POSTGRES_DB = "sure_production";
        SELF_HOSTED = "true";
        RAILS_FORCE_SSL = "false";
        RAILS_ASSUME_SSL = "true";
        DB_HOST = "db";
        DB_PORT = "5432";
        REDIS_URL = "redis://redis:6379/1";
        ONBOARDING_STATE = "invite_only";
    };
in {
    networking.firewall.allowedTCPPorts = [ 4000 4001 ];

    sops.secrets."finance/secret_key_base" = {};
    sops.secrets."finance/postgres_password" = {};

    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [ "@sureSecretKeyBase@" "@surePostgresPassword@" ]
            [
                config.sops.placeholder."finance/secret_key_base"
                config.sops.placeholder."finance/postgres_password"
            ]
            ''
                SECRET_KEY_BASE=@sureSecretKeyBase@
                POSTGRES_PASSWORD=@surePostgresPassword@
            '';
        mode = "0400";
        owner = "server";
    };

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks.${projectName} = { uid = cfg.userUid; };

    virtualisation.quadlet.containers = {
        "${projectName}-db" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-db";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "db" ];
                Image = "docker.io/library/postgres:16";
                Environment = {
                    POSTGRES_USER = "sure_user";
                    POSTGRES_DB = "sure_production";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${cfg.paths.data.hot}/finance-db:/var/lib/postgresql/data" ];
                PublishPort = [ "4001:5432" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-redis" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-redis";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "redis" ];
                Image = "docker.io/library/redis:7-alpine";
                Volume = [ "${cfg.paths.cache}/finance:/data" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-web" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-web";
                Network = [ "${projectName}.network" ];
                Image = "ghcr.io/we-promise/sure:stable";
                Environment = railsEnv;
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${cfg.paths.data.hot}/finance:/rails/storage" ];
                PublishPort = [ "4000:3000" ];
            };
            unitConfig = {
                Requires = [ "${projectName}-db.service" "${projectName}-redis.service" ];
                After = [ "${projectName}-db.service" "${projectName}-redis.service" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-worker" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-worker";
                Network = [ "${projectName}.network" ];
                Image = "ghcr.io/we-promise/sure:stable";
                Exec = "bundle exec sidekiq";
                Environment = railsEnv;
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${cfg.paths.data.hot}/finance:/rails/storage" ];
            };
            unitConfig = {
                Requires = [ "${projectName}-db.service" "${projectName}-redis.service" ];
                After = [ "${projectName}-db.service" "${projectName}-redis.service" ];
            };
            serviceConfig.Restart = "always";
        };
    };
}
