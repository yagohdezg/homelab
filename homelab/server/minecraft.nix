{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [ jdk21_headless ];

    # networking.firewall.allowedTCPPorts = [ 25565 25566 ];
    # home-manager.users.server = {
    #     home.file."docker/minecraft-compose.yml" = {
    #         source = ../docker/minecraft-compose.yml;
    #     };
    #     home.file."docker/minecraft-2-compose.yml" = {
    #         source = ../docker/minecraft-2-compose.yml;
    #     };
    # };
}