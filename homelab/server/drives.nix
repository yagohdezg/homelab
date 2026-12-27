{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
in {
    environment.systemPackages = with pkgs; [ mergerfs smartmontools ];
    services.smartd.enable = true;
    services.fstrim = {
        enable = true;
        interval = "weekly";
    };
    boot.kernelParams = [ "ahci.mobile_lpm_policy=1" ];

    fileSystems."/mnt/disks/disk1" = {
        device = "UUID=9711a133-d4d6-4b83-ba06-cc60c3e95f8f";
        fsType = "ext4";
        options = [ "noatime" "errors=remount-ro" ];
    };

    fileSystems."/mnt/disks/disk2" = {
        device = "UUID=84fc78da-12a6-46c6-a97c-e0d3d89e09d1";
        fsType = "ext4";
        options = [ "noatime" "errors=remount-ro" ];
    };

    fileSystems."/mnt/disks/ssd-scratch" = {
        device = "UUID=b38e10c6-6966-4853-95be-4ef6f31ad04a";
        fsType = "ext4";
        options = [ "noatime" "nofail" ];
    };

    systemd.services.ssd-scratch-dirs = {
        description = "Create scratch directories on SSD";
        wantedBy = [ "multi-user.target" ];
        after = [ "local-fs.target" ];
        unitConfig = {
            RequiresMountsFor = [ "/mnt/disks/ssd-scratch" ];
            ConditionPathIsMountPoint = "/mnt/disks/ssd-scratch";
        };
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.coreutils}/bin/install -d -m 0700 -o ${cfg.t3User} -g ${cfg.t3Group} /mnt/disks/ssd-scratch/t3-worktrees";
        };
    };

    fileSystems."/storage" = {
        depends = [
            "/mnt/disks/disk1"
            "/mnt/disks/disk2"
        ];
        fsType = "fuse.mergerfs";
        device = "/mnt/disks/disk1:/mnt/disks/disk2";
        options = [
            "defaults"
            "allow_other"
            "cache.files=partial"
            "dropcacheonclose=true"
            "category.create=mfs"
            "moveonenospc=true"
            "minfreespace=50G"
            "cache.readdir=true"
            "cache.statfs=60"
            "cache.attr=1"
            "cache.entry=1"
            "cache.negative_entry=1"
            "ignorepponrename=true"
        ];
    };
}
