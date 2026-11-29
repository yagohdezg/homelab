{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    name = "storage-inventory";

    immich = "${cfg.paths.data.cold}/immich";
    nextcloud = "${cfg.paths.data.cold}/nextcloud/data";

    targets = [
        "${cfg.paths.data.cold}/media"
        "${immich}/upload"
        "${immich}/library"
        "${immich}/profile"
        "${nextcloud}/*/files"
        "${nextcloud}/__groupfolders/[0-9]*"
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
            TARGET_DIRS = lib.concatStringsSep " " targets;
            STATE_DIR = "/var/lib/${name}";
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
            AmbientCapabilities = [ "CAP_DAC_READ_SEARCH" ];
            CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
            StateDirectory = name;
            StateDirectoryMode = "0755";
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
