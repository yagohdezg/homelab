{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    name = "storage-inventory";
    textfileDir = "/var/lib/prometheus-node-exporter-textfile";

    inventoryMetrics = pkgs.writeShellApplication {
        name = "storage-inventory-metrics";
        runtimeInputs = [ pkgs.duckdb pkgs.coreutils ];
        text = builtins.readFile ../scripts/storage-inventory-metrics.sh;
    };

    diskRoots = [
        "/mnt/disks/disk1"
        "/mnt/disks/disk2"
    ];

    relTargets = [
        "media"
        "immich/upload"
        "immich/library"
        "immich/profile"
        "nextcloud/data/*/files"
        "nextcloud/data/__groupfolders/[0-9]*"
    ];
in {
    users.users.${name} = {
        isSystemUser = true;
        group = name;
    };
    users.groups.${name} = {};

    systemd.services.${name} = {
        description = "Inventory service data trees into DuckDB";
        environment = {
            COLD_MOUNT = cfg.paths.data.cold;
            DISK_ROOTS = lib.concatStringsSep " " diskRoots;
            REL_TARGETS = lib.concatStringsSep " " relTargets;
            STATE_DIR = "/var/lib/${name}";
            TEXTFILE_DIR = textfileDir;
        };
        serviceConfig = {
            Type = "oneshot";
            User = name;
            Group = name;
            ExecStart = lib.getExe (pkgs.writeShellApplication {
                inherit name;
                runtimeInputs = [ pkgs.duckdb pkgs.ffmpeg-headless pkgs.findutils pkgs.coreutils pkgs.gawk pkgs.gnugrep ];
                text = builtins.readFile ../scripts/storage-inventory.sh;
            });
            ExecStopPost = [
                "+${inventoryMetrics}/bin/storage-inventory-metrics /var/lib/${name}/inventory.duckdb"
            ];
            AmbientCapabilities = [ "CAP_DAC_READ_SEARCH" ];
            CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
            StateDirectory = name;
            StateDirectoryMode = "0755";
            ReadWritePaths = [ textfileDir ];
            UMask = "0022";
            Nice = 19;
            IOSchedulingClass = "idle";
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            NoNewPrivileges = true;
        };
    };

    systemd.timers.${name} = {
        description = "Daily incremental storage inventory";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "*-*-* 05:00:00";
            Persistent = true;
        };
    };
}
