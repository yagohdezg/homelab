{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
        jellyfin-ffmpeg
    ];
    users.users.jellyfin = {
        isNormalUser = true;
        extraGroups = [ "video" "render" ];
        openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAA... user@host"
        ];
    };
}