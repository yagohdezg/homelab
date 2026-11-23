{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.food;
    svc = cfg.services.food;
    projectName = "food";

    # nginx on the mac-mini proxies food.${cfg.dns} here over the WireGuard hub
    # (see modules/site.nix).
    port = svc.port;

    dataDir = "${cfg.paths.data.hot}/${projectName}";
    dbDir = "${dataDir}/db";
    mediaDir = "${dataDir}/media";
    staticDir = "${dataDir}/static";

    # Tandoor's bundled nginx runs its workers as the unprivileged `nginx`
    # user and serves /service-worker.js and /media directly from these bind
    # mounts, so they must be traversable by that user. The 0700 dataDir above
    # still keeps them private on the host.
    makeDirs = [
        "${pkgs.coreutils}/bin/install -d -m 0755 ${dbDir}"
        "${pkgs.coreutils}/bin/install -d -m 0755 ${mediaDir}"
        "${pkgs.coreutils}/bin/install -d -m 0755 ${staticDir}"
    ];
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    systemd.tmpfiles.rules = [
        "d ${dataDir} 0700 ${stack.user} ${stack.user} -"
    ];

    sops.secrets."${projectName}/secret_key" = {};
    sops.secrets."${projectName}/postgres_password" = {};

    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [ "@secretKey@" "@postgresPassword@" ]
            [
                config.sops.placeholder."${projectName}/secret_key"
                config.sops.placeholder."${projectName}/postgres_password"
            ]
            ''
                SECRET_KEY=@secretKey@
                POSTGRES_PASSWORD=@postgresPassword@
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
                Image = "docker.io/library/postgres:16-alpine";
                Environment = {
                    TZ = cfg.timezone;
                    POSTGRES_USER = "tandoor";
                    POSTGRES_DB = "tandoor";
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
                Image = "docker.io/vabene1111/recipes:latest";
                PublishPort = [ "${toString port}:80" ];
                Environment = {
                    TZ = cfg.timezone;
                    ALLOWED_HOSTS = "food.${cfg.dns}";
                    CSRF_TRUSTED_ORIGINS = "https://food.${cfg.dns}";
                    # Tandoor's bundled nginx fronts gunicorn, so the app sees
                    # two proxies: its own and the mac-mini's.
                    ALLAUTH_TRUSTED_PROXY_COUNT = "2";
                    DB_ENGINE = "django.db.backends.postgresql";
                    POSTGRES_HOST = "${projectName}-db";
                    POSTGRES_PORT = "5432";
                    POSTGRES_USER = "tandoor";
                    POSTGRES_DB = "tandoor";
                    ENABLE_SIGNUP = if svc.enableSignup then "1" else "0";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [
                    "${mediaDir}:/opt/recipes/mediafiles"
                    "${staticDir}:/opt/recipes/staticfiles"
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
