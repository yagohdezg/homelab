{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [ jdk21_headless ];
    
    systemd.services.minecraft = {
        enable = true;
        description = "minecraft docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            Environment = "PATH=${pkgs.docker}/bin:${pkgs.docker-compose}/bin:${pkgs.docker-compose}/bin:/run/current-system/sw/bin";
            ExecStart = "${pkgs.bash}/bin/bash /home/server/docker-start.sh minecraft";
            ExecStartPre = "${pkgs.coreutils}/bin/sleep 4";
            ExecStop = ''
            ${pkgs.docker}/bin/docker stop minecraft-server1-1 -t 0 && 
            ${pkgs.docker}/bin/docker stop minecraft-server2-1 -t 0
            '';
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };

    networking.firewall.allowedTCPPorts = [ 25565 25566 ];
    home-manager.users.server = {
        home.file."docker/minecraft-compose.yml" = {
            text = ''
                services:
                    server1:
                        image: itzg/minecraft-server
                        tty: true
                        stdin_open: true
                        ports:
                            - "25565:25565"
                        environment:
                            EULA: "TRUE"
                            TYPE: "FORGE"
                            VERSION: "1.20.1"
                            FORGE_VERSION: "47.3.33"
                            INIT_MEMORY: 2G
                            MAX_MEMORY: 6G
                        volumes:
                            - /home/server/minecraft/server1:/data
                        deploy:
                            resources:
                                limits:
                                    cpus: 3
                                    memory: 6gb
            '';
        };
    };
}