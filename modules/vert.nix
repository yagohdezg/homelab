{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    projectName = "vert";

    frontendPort = 3012;
    vertdPort = 24153;

    frontendImage = "localhost/vert:latest";
    vertdImage = "ghcr.io/vert-sh/vertd:latest";

    vertRef = "https://github.com/VERT-sh/VERT.git#main";

    vertdData = "${cfg.paths.data.hot}/vertd";

    registriesConf = pkgs.writeText "vert-build-registries.conf" ''
        unqualified-search-registries = ["docker.io"]
    '';
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [
        frontendPort
        vertdPort
    ];

    systemd.tmpfiles.rules = [
        "d ${vertdData} 0700 ${cfg.user} ${config.users.users.${cfg.user}.group} -"
    ];

    virtualisation.quadlet.builds."${projectName}-frontend" = {
        uid = cfg.userUid;
        buildConfig = {
            ImageTag = frontendImage;
            SetWorkingDirectory = vertRef;
            PodmanArgs = [
                "--format=docker"
                "--registries-conf=${registriesConf}"
            ];
            BuildArg = [
                "PUB_ENV=production"
                "PUB_HOSTNAME=vert.${cfg.dns}"
                "PUB_VERTD_URL=https://vert.${cfg.dns}"
                "PUB_PLAUSIBLE_URL="
                "PUB_DONATION_URL="
                "PUB_STRIPE_KEY="
                "PUB_DISABLE_ALL_EXTERNAL_REQUESTS=false"
                "PUB_DISABLE_FAILURE_BLOCKS=false"
            ];
        };
        serviceConfig.TimeoutStartSec = 1800;
    };

    systemd.user.services."${projectName}-frontend-build".path = [ pkgs.git ];

    virtualisation.quadlet.containers = {
        "${projectName}-frontend" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = projectName;
                Image = frontendImage;
                PublishPort = [ "${toString frontendPort}:80" ];
            };
            unitConfig = {
                Requires = [ "${projectName}-frontend-build.service" ];
                After = [ "${projectName}-frontend-build.service" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}d" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}d";
                Image = vertdImage;
                Entrypoint = "/app/vertd";
                WorkingDir = "/data";
                PublishPort = [ "${toString vertdPort}:${toString vertdPort}" ];
                AddDevice = [ "/dev/dri:/dev/dri" ];
                Environment = {
                    PORT = toString vertdPort;
                    VERTD_FORCE_GPU = "intel";
                    PUBLIC_URL = "https://vert.${cfg.dns}";
                };
                Volume = [ "${vertdData}:/data" ];
                Memory = "6g";
            };
            serviceConfig = {
                Restart = "always";
                ExecStartPre = [ "${pkgs.coreutils}/bin/mkdir -p ${vertdData}" ];
            };
        };
    };
}
