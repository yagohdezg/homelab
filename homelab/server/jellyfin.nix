{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {
    systemd.services.jellyfin = {
        enable = true;
        description = "jellyfin docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            Environment = "PATH=${pkgs.docker}/bin:${pkgs.docker-compose}/bin:${pkgs.docker-compose}/bin:/run/current-system/sw/bin";
            ExecStart = "${pkgs.bash}/bin/bash /home/server/docker-start.sh jellyfin";
            ExecStartPre = "${pkgs.coreutils}/bin/sleep 4";
            ExecStop = "${pkgs.docker}/bin/docker stop jellyfin-jellyfin-1 -t 0";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };

    networking.firewall.allowedTCPPorts = [ 8096 ];
    home-manager.users.server = {
        home.file."docker/jellyfin-compose.yml" = {
            text = ''
                services:
                    jellyfin:
                        image: docker.io/jellyfin/jellyfin:latest
                        restart: 'unless-stopped'
                        devices:
                            - /dev/dri:/dev/dri
                        ports:
                            - 8096:8096/tcp
                        environment:
                            - JELLYFIN_PublishedServerUrl=http://localhost:8096
                            - PUID=${UID}
                            - PGID=${GID}
                        volumes:
                            - /home/server/jellyfin/config:/config
                            - /home/server/jellyfin/cache:/cache
                            - /storage/jellyfin:/media
            '';
        };
    };
}