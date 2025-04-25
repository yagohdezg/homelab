{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
in {
    environment.systemPackages = with pkgs; [ mergerfs smartmontools ];
    fileSystems."/mnt/disks/disk1" = {
        device = "UUID=9711a133-d4d6-4b83-ba06-cc60c3e95f8f";
        fsType = "ext4";
        # options = [ "uid=${UID}" "gid=${GID}" ];
    };

    fileSystems."/storage" = {
        depends = [
            "/mnt/disks/disk1"
        ];
        fsType = "fuse.mergerfs";
        device = "/mnt/disks/*";
        options = [ "defaults" "allow_other" "cache.files=partial" "dropcacheonclose=true" "category.create=mfs" ];
    #     options = [ "defaults" "allow_other" "direct_io" "cache.files=partial" "category.create=mfs" ];
    };
}