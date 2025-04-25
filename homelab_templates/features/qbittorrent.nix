{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {
    systemd.services.qbittorrent = {
        enable = true;
        description = "Qbittorrent docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            Environment = "PATH=${pkgs.docker}/bin:${pkgs.docker-compose}/bin:${pkgs.docker-compose}/bin:/run/current-system/sw/bin";
            ExecStart = "${pkgs.bash}/bin/bash /home/server/docker-start.sh qbittorrent";
            ExecStartPre = "${pkgs.coreutils}/bin/sleep 4";
            ExecStop = "${pkgs.docker}/bin/docker stop qbittorrent-qbit-1 -t 0";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };

    networking.firewall.allowedTCPPorts = [ 8080 ];
    home-manager.users.server = {
        home.file."docker/qbittorrent-dockerfile" = {
            text = ''
                FROM docker.io/linuxserver/qbittorrent:latest

                RUN curl https://api.github.com/repos/VueTorrent/VueTorrent/releases/latest \
                    | jq ".assets[0].browser_download_url" \
                    | xargs wget && \
                    unzip vuetorrent.zip &&\
                    rm vuetorrent.zip

                ENTRYPOINT [ "/init" ]
            '';
        };
        home.file."docker/qbittorrent-compose.yml" = {
            text = ''
                services:
                    qbit:
                        build:
                            context: ./
                            dockerfile: qbittorrent-dockerfile
                        restart: unless-stopped
                        environment:
                            - TZ=Europe/madrid
                            - WEBUI_PORT=8080
                            - PUID=${UID}
                            - PGID=${GID}
                        volumes:
                            - /home/server/qbittorrent:/config
                            - /home/server/media:/downloads
                        ports:
                            - '8080:8080'
                            - '6881:6881'
                            - '6881:6881/udp'
                        deploy:
                            resources:
                                limits:
                                    cpus: 1
                                    memory: 6gb
            '';
        };
    };
}