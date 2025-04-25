{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {
    # systemd.services.qbittorrent = {
    #     enable = true;
    #     description = "nextcloud docker service";
    #     after = [ "docker.service" ];
    #     serviceConfig = {
    #         Type = "simple";
    #         Environment = "PATH=${pkgs.docker}/bin:${pkgs.docker-compose}/bin:${pkgs.docker-compose}/bin:/run/current-system/sw/bin";
    #         ExecStart = "${pkgs.bash}/bin/bash /home/server/docker-start.sh nextcloud";
    #         ExecStartPre = "${pkgs.coreutils}/bin/sleep 4";
    #         ExecStop = "${pkgs.docker}/bin/docker stop nextcloud-qbit-1 -t 0";
    #         Restart = "on-failure";
    #     };
    #     wantedBy = [ "multi-user.target" ];
    # };

    networking.firewall.allowedTCPPorts = [ 8091 ];
    home-manager.users.server = {
        home.file."docker/nextcloud-compose.yml" = {
            text = ''
                services:
                    db:
                        image: docker.io/library/mariadb:latest
                        restart: unless-stopped
                        # command: ["sh", "-c", "rm -f /var/lib/mysql/tc.log"]
                        command: "--tc-heuristic-recover=0"
                        volumes:
                            - /storage/nextcloud/db:/var/lib/mysql
                        environment:
                            - MYSQL_ROOT_PASSWORD=REDACTED
                            - MYSQL_DATABASE=ncdb
                            - MYSQL_USER=nextcloud
                            - MYSQL_PASSWORD=REDACTED
                        deploy:
                            resources:
                                limits:
                                    memory: 512M

                    data:
                        image: docker.io/library/nextcloud:latest
                        ports:
                            - "8091:80"
                        volumes:
                            - /storage/nextcloud/data:/var/www/html
                        environment:
                            - PUID=${UID}
                            - PGID=${GID}
                            - MYSQL_DATABASE=ncdb
                            - MYSQL_USER=nextcloud
                            - MYSQL_PASSWORD=REDACTED
                            - MYSQL_HOST=db
                            - NEXTCLOUD_TRUSTED_DOMAINS=example.com
                            - OVERWRITEHOST=example.com:33783
                            - OVERWRITEPROTOCOL=https
                        depends_on:
                            - db
                        deploy:
                            resources:
                                limits:
                                    memory: 1G
            '';
        };
    };
}