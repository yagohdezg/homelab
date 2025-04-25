{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {
    systemd.services.nextcloud = {
        enable = true;
        description = "nextcloud docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            Environment = "PATH=${pkgs.docker}/bin:${pkgs.docker-compose}/bin:${pkgs.docker-compose}/bin:/run/current-system/sw/bin";
            ExecStart = "${pkgs.bash}/bin/bash /home/server/docker-start.sh nextcloud";
            ExecStartPre = "${pkgs.coreutils}/bin/sleep 4";
            ExecStop = "${pkgs.docker}/bin/docker stop nextcloud-data-1 -t 0 && ${pkgs.docker}/bin/docker stop nextcloud-db-1 -t 0 ";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };

    networking.firewall.allowedTCPPorts = [ 8091 ];
    home-manager.users.server = {
        home.file."docker/nextcloud-compose.yml" = {
            text = ''
                services:
                    data:
                        image: docker.io/library/nextcloud:latest
                        ports:
                            - "8091:80"
                        volumes:
                            - /storage/nextcloud/data:/var/www/html/data
                            - /home/server/nextcloud/config:/var/www/html
                        environment:
                            - MYSQL_DATABASE=ncdb
                            - MYSQL_USER=nextcloud
                            - MYSQL_PASSWORD=REDACTED
                            - MYSQL_HOST=db
                            - NEXTCLOUD_ADMIN_USER=admin
                            - NEXTCLOUD_ADMIN_PASSWORD=REDACTED
                            - NEXTCLOUD_TRUSTED_DOMAINS=example.com
                            - NC_skeletondirectory=
                            - OVERWRITEHOST=example.com:33783
                            - OVERWRITEPROTOCOL=https
                        depends_on:
                            - db

                    db:
                        image: docker.io/library/mariadb:latest
                        volumes:
                            - /home/server/nextcloud/db:/var/lib/mysql
                        environment:
                            - MYSQL_ROOT_PASSWORD=REDACTED
                            - MYSQL_DATABASE=ncdb
                            - MYSQL_USER=nextcloud
                            - MYSQL_PASSWORD=REDACTED
                            '';
        };
    };
}