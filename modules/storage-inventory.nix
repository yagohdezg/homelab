{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    name = "storage-inventory";

    immich = "${cfg.paths.data.cold}/immich";
    nextcloud = "${cfg.paths.data.cold}/nextcloud/data";

    # Shell globs, expanded by the script at run time; patterns with no match are
    # skipped. Only originals are listed: Immich thumbs/encoded-video/backups and
    # Nextcloud appdata (previews), cache, uploads (chunks), trash and versions are
    # left out.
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

    # Incremental DuckDB inventory of the service data trees (inode/hardlink
    # analysis, growth, codecs). The trees belong to different stack users, so the
    # service reads them through CAP_DAC_READ_SEARCH (read and traverse only)
    # instead of running as root. The published snapshot is world-readable at
    # /var/lib/storage-inventory/inventory.duckdb.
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
                runtimeInputs = [ pkgs.duckdb pkgs.ffmpeg-headless pkgs.findutils pkgs.coreutils ];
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
            OnCalendar = "*-*-* 03:00:00";
            Persistent = true;
        };
    };
}
