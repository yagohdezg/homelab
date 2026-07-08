{ config, lib, pkgs, ... }:

let 
    projectName = "nextcloud";
in {
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 3000 3001);

    sops.secrets."${projectName}/onlyoffice_jwt" = {};
    sops.secrets."${projectName}/mysql_password" = {};
    sops.secrets."${projectName}/mysql_root_password" = {};
    sops.secrets."${projectName}/admin_password" = {};
    sops.templates."${projectName}.yml" = {
        content = builtins.replaceStrings
            [ 
                "@dataPathHot@"
                "@dataPathCold@"
                "@configPath@"
                "@macMiniHost@"
                "@siteDns@"
                "@onlyofficeJwtSecret@"
                "@mysqlPassword@"
                "@mysqlRootPassword@"
                "@nextcloudAdminPassword@"
            ]
            [
                config.homelab.paths.data.hot
                config.homelab.paths.data.cold
                config.homelab.paths.config
                config.homelab.hosts.mac-mini.ip
                config.sops.placeholder."site/dns"
                config.sops.placeholder."${projectName}/onlyoffice_jwt"
                config.sops.placeholder."${projectName}/mysql_password"
                config.sops.placeholder."${projectName}/mysql_root_password"
                config.sops.placeholder."${projectName}/admin_password"
            ]
            (builtins.readFile "../images/${projectName}.yml");
        
        mode = "0400";
        owner = "server";
    };
    
    systemd.services = podman.mkPodmanComposeService {
        name = projectName;
        composeFile = config.sops.templates."${projectName}.yml".path;
    };

    # Nextcloud backup
    services.restic.backups = {
        nextcloud = {
            # Matches User = "server"
            user = "server";
            repository = "rclone:gdrive-nextcloud:/nextcloud";
            passwordFile = "/etc/nixos/secrets/restic-nextcloud";
            
            paths = [
                "${config.homelab.paths.config}/nextcloud"
                "${config.homelab.paths.data.hot}/nextcloud"
                "${config.homelab.paths.data.cold}/nextcloud"
            ];
            
            # Translates your specific backup flags
            extraBackupArgs = [
                "--read-concurrency" "8"
                "-vv"
            ];

            # The native module requires a timerConfig to automate the run
            timerConfig = {
                OnCalendar = "daily"; # Adjust to your preferred schedule
                Persistent = true;
            };
        };
    };
}