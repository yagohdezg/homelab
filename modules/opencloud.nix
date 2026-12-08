{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.files;
    svc = cfg.services.opencloud;
    projectName = "opencloud";

    port = svc.port;
    image = "docker.io/opencloudeu/opencloud:${svc.version}";
    thumbsNet = "${projectName}-thumbnails";

    dataDir = "${cfg.paths.data.hot}/${projectName}";
    configDir = "${dataDir}/config";
    stateDir = "${dataDir}/data";
    usersDir = "${cfg.paths.data.cold}/${projectName}/users";

    makeDirs = [
        "${pkgs.coreutils}/bin/install -d -m 0750 ${configDir}"
        "${pkgs.coreutils}/bin/install -d -m 0750 ${stateDir}"
        "${pkgs.coreutils}/bin/install -d -m 0750 ${stateDir}/storage"
        "${pkgs.coreutils}/bin/install -d -m 0750 ${usersDir}"
    ];

    logEnv = {
        OC_LOG_LEVEL = "warn";
        OC_LOG_COLOR = "false";
        OC_LOG_PRETTY = "false";
    };
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    systemd.tmpfiles.rules = [
        "d ${dataDir} 0750 ${stack.user} ${stack.user} -"
        "d ${cfg.paths.data.cold}/${projectName} 0750 ${stack.user} ${stack.user} -"
    ];

    sops.secrets."${projectName}/admin_password" = {};

    sops.templates."${projectName}.env" = {
        content = ''
            IDM_ADMIN_PASSWORD=${config.sops.placeholder."${projectName}/admin_password"}
        '';
        mode = "0400";
        owner = stack.user;
    };

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks = {
        ${projectName} = { uid = stack.uid; };
        ${thumbsNet} = {
            uid = stack.uid;
            networkConfig.Internal = true;
        };
    };

    virtualisation.quadlet.containers = {
        "${projectName}-thumbnails" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-thumbnails";
                Network = [ "${thumbsNet}.network" ];
                NetworkAlias = [ "thumbnails" ];
                Image = image;
                Exec = "thumbnails server";
                User = "1000:1000";
                ReadOnly = true;
                Tmpfs = [ "/tmp:size=256m" ];
                DropCapability = [ "ALL" ];
                NoNewPrivileges = true;
                Environment = logEnv // {
                    THUMBNAILS_HTTP_ADDR = "0.0.0.0:9186";
                    MICRO_REGISTRY = "memory";
                };
                HealthCmd = "opencloud thumbnails health";
                HealthInterval = "30s";
                HealthTimeout = "5s";
                HealthRetries = 10;
                HealthStartPeriod = "5s";
            };
            serviceConfig.Restart = "always";
        };

        ${projectName} = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = projectName;
                Network = [ "${projectName}.network" "${thumbsNet}.network" ];
                Image = image;
                User = "1000:1000";
                UserNS = "keep-id:uid=1000,gid=1000";
                Entrypoint = "/bin/sh";
                Exec = ''-c "opencloud init || true; opencloud server"'';
                PublishPort = [ "${toString port}:9200" ];
                Environment = logEnv // {
                    TZ = cfg.timezone;
                    OC_URL = "https://cloud.${cfg.dns}";
                    OC_INSECURE = "false";
                    PROXY_TLS = "false";
                    PROXY_HTTP_ADDR = "0.0.0.0:9200";
                    PROXY_ENABLE_BASIC_AUTH = "false";
                    IDM_CREATE_DEMO_USERS = "false";
                    FRONTEND_ARCHIVER_MAX_SIZE = "10000000000";
                    FRONTEND_CHECK_FOR_UPDATES = "false";
                    OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD = "true";
                    OC_ENABLE_GUEST_LINKS = "false";
                    OC_EXCLUDE_RUN_SERVICES = "thumbnails";
                    WEBDAV_THUMBNAILS_GENERATOR_URL = "http://thumbnails:9186";
                    STORAGE_USERS_DRIVER = "posix";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [
                    "${configDir}:/etc/opencloud"
                    "${stateDir}:/var/lib/opencloud"
                    "${usersDir}:/var/lib/opencloud/storage/users"
                ];
            };
            unitConfig = {
                Requires = [ "${projectName}-thumbnails.service" ];
                After = [ "${projectName}-thumbnails.service" ];
            };
            serviceConfig = {
                Restart = "always";
                ExecStartPre = makeDirs;
            };
        };
    };
}
