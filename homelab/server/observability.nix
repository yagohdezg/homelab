{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {

}