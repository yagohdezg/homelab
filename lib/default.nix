{ lib, pkgs }:

{
    mkPodmanComposeService = {
        name,
        composeFile,
        preDown ? true,
        restart ? "on-failure",
        timeoutStopSec ? 60,
        description ? null,
        user ? "server",
        wants ? [ "network-online.target" ],
        after ? [ ],
    }:
    let
        desc = if description != null then description else "${name} podman compose service";
    in
    {
        ${name} = {
            enable = true;
            description = desc;
            wants = wants;
            after = [ "podman.target" "network-online.target" ] ++ after;
            path = with pkgs; [ podman podman-compose ];

            serviceConfig = {
                Type = "simple";
                User = user;
                ExecStart = "${pkgs.podman}/bin/podman compose --project-name ${name} -f ${composeFile} up";
                ExecStop = "${pkgs.podman}/bin/podman compose --project-name ${name} -f ${composeFile} down";
                Restart = restart;
                TimeoutStopSec = toString timeoutStopSec;
            } // lib.optionalAttrs preDown {
                ExecStartPre = "-${pkgs.podman}/bin/podman compose --project-name ${name} -f ${composeFile} down";
            };

            wantedBy = [ "multi-user.target" ];
        };
    };
}