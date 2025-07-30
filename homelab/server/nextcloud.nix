{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {
    networking.firewall.allowedTCPPorts = [ 8091 ];
    home-manager.users.server = {
        home.file."docker/nextcloud-compose.yml" = {
            source = ../docker/nextcloud-compose.yml;
        };
    };
}