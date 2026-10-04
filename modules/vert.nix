{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.vert;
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
        "d ${vertdData} 0700 ${stack.user} ${stack.user} -"
    ];

    virtualisation.quadlet.builds."${projectName}-frontend" = {
        uid = stack.uid;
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
        serviceConfig = {
            TimeoutStartSec = 1800;
            # Upstream clone + bun install need DNS; retry instead of staying
            # failed if the build fires before the network is up.
            Restart = "on-failure";
            RestartSec = 30;
        };
    };

    systemd.user.services."${projectName}-frontend-build".path = [ pkgs.git ];

    virtualisation.quadlet.containers = {
        "${projectName}-frontend" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = projectName;
                Image = frontendImage;
                PublishPort = [ "${toString frontendPort}:80" ];
            };
            unitConfig = {
                Requires = [ "${projectName}-frontend-build.service" ];
                After = [ "${projectName}-frontend-build.service" ];
                # The image only exists once the build finishes; keep retrying
                # instead of hitting systemd's start limit and staying dead.
                StartLimitIntervalSec = 0;
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}d" = {
            uid = stack.uid;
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
