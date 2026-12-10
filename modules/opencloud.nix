{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.files;
    svc = cfg.services.opencloud;
    projectName = "opencloud";

    port = svc.port;
    image = "${svc.image}:${svc.version}";
    thumbsNet = "${projectName}-thumbnails";

    publicUrl = "https://files.${cfg.dns}";
    officeUrl = "https://office.${cfg.dns}";
    officeApp = "OnlyOffice";

    dataDir = "${cfg.paths.data.hot}/${projectName}";
    configDir = "${dataDir}/config";
    stateDir = "${dataDir}/data";

    makeDirs = [
        "${pkgs.coreutils}/bin/install -d -m 0750 ${configDir}"
        "${pkgs.coreutils}/bin/install -d -m 0750 ${stateDir}"
        "${pkgs.coreutils}/bin/install -d -m 0750 ${stateDir}/storage"
        "${pkgs.coreutils}/bin/install -d -m 0750 ${stateDir}/storage/users"
    ];

    self' = "'self'";

    cspFile = pkgs.writeText "opencloud-csp.yaml" (builtins.toJSON {
        directives = {
            child-src = [ self' ];
            connect-src = [
                self'
                "blob:"
                "https://raw.githubusercontent.com/opencloud-eu/awesome-apps/"
                "${officeUrl}/"
                "https://tile.openstreetmap.org/"
            ];
            default-src = [ "'none'" ];
            font-src = [ self' ];
            frame-ancestors = [ self' ];
            frame-src = [
                self'
                "blob:"
                "https://embed.diagrams.net/"
                "${officeUrl}/"
                "https://docs.opencloud.eu"
            ];
            img-src = [
                self'
                "data:"
                "blob:"
                "https://raw.githubusercontent.com/opencloud-eu/awesome-apps/"
                "https://tile.openstreetmap.org/"
                "${officeUrl}/"
            ];
            manifest-src = [ self' ];
            media-src = [ self' "blob:" ];
            object-src = [ self' "blob:" ];
            script-src = [ self' "'unsafe-inline'" ];
            style-src = [ self' "'unsafe-inline'" "blob:" ];
            worker-src = [ self' "blob:" ];
        };
    });

    mkMime = mime: ext: name: creatable: {
        mime_type = mime;
        extension = ext;
        inherit name;
        description = name;
        icon = "";
        default_app = officeApp;
        allow_creation = creatable;
    };

    appRegistryFile = pkgs.writeText "opencloud-app-registry.yaml" (builtins.toJSON {
        app_registry.mimetypes = [
            {
                mime_type = "application/pdf";
                extension = "pdf";
                name = "PDF";
                description = "PDF document";
                icon = "";
                default_app = "";
                allow_creation = false;
            }
            (mkMime "application/vnd.openxmlformats-officedocument.wordprocessingml.document" "docx" "Microsoft Word" true)
            (mkMime "application/vnd.openxmlformats-officedocument.wordprocessingml.form" "docxf" "Form Document" true)
            (mkMime "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" "xlsx" "Microsoft Excel" true)
            (mkMime "application/vnd.openxmlformats-officedocument.presentationml.presentation" "pptx" "Microsoft PowerPoint" true)
            (mkMime "application/vnd.oasis.opendocument.text" "odt" "OpenDocument" false)
            (mkMime "application/vnd.oasis.opendocument.spreadsheet" "ods" "OpenSpreadsheet" false)
            (mkMime "application/vnd.oasis.opendocument.presentation" "odp" "OpenPresentation" false)
        ];
    });

    userDefaultQuota = 75 * 1000 * 1000 * 1000;
    spaceDefaultQuota = 10 * 1000 * 1000 * 1000;

    proxyFile = pkgs.writeText "opencloud-proxy.yaml" (builtins.toJSON {
        role_quotas = {
            "d7beeea8-8ff4-406b-8fb6-ab2dd81e6b11" = userDefaultQuota;
            "2aadd357-682c-406b-8874-293091995fdd" = userDefaultQuota;
        };
    });

    logEnv = {
        OC_LOG_LEVEL = "warn";
        OC_LOG_COLOR = "false";
        OC_LOG_PRETTY = "false";
    };
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    systemd.tmpfiles.rules = [
        "d ${dataDir} 0750 ${stack.user} ${stack.user} -"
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
                    OC_URL = publicUrl;
                    OC_INSECURE = "false";
                    PROXY_TLS = "false";
                    PROXY_HTTP_ADDR = "0.0.0.0:9200";
                    PROXY_ENABLE_BASIC_AUTH = "false";
                    PROXY_CSP_CONFIG_FILE_LOCATION = "/etc/opencloud/csp.yaml";
                    IDM_CREATE_DEMO_USERS = "false";
                    FRONTEND_ARCHIVER_MAX_SIZE = "10000000000";
                    FRONTEND_CHECK_FOR_UPDATES = "false";
                    OC_SPACES_DEFAULT_QUOTA = toString spaceDefaultQuota;
                    OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD = "true";
                    OC_ENABLE_GUEST_LINKS = "false";
                    OC_EXCLUDE_RUN_SERVICES = "thumbnails";
                    OC_ADD_RUN_SERVICES = "collaboration";
                    WEBDAV_THUMBNAILS_GENERATOR_URL = "http://thumbnails:9186";
                    STORAGE_USERS_DRIVER = "posix";
                    STORAGE_USERS_POSIX_WATCH_FS = "false";
                    COLLABORATION_WOPI_SRC = publicUrl;
                    COLLABORATION_APP_NAME = officeApp;
                    COLLABORATION_APP_PRODUCT = officeApp;
                    COLLABORATION_APP_ADDR = officeUrl;
                    COLLABORATION_APP_ICON = "${officeUrl}/web-apps/apps/documenteditor/main/resources/img/favicon.ico";
                    COLLABORATION_APP_INSECURE = "false";
                    COLLABORATION_CS3API_DATAGATEWAY_INSECURE = "true";
                    COLLABORATION_APP_PROOF_DISABLE = "true";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [
                    "${configDir}:/etc/opencloud"
                    "${stateDir}:/var/lib/opencloud"
                    "${cspFile}:/etc/opencloud/csp.yaml:ro"
                    "${appRegistryFile}:/etc/opencloud/app-registry.yaml:ro"
                    "${proxyFile}:/etc/opencloud/proxy.yaml:ro"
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
