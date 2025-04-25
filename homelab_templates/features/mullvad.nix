{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [ mullvad-vpn mullvad ];
    networking.nameservers = [ "1.1.1.1" "1.0.0.1" ];

    services.resolved = {
        enable = true;
        dnssec = "true";
        domains = [ "~." ];
        fallbackDns = [ "1.1.1.1" "1.0.0.1" ];
        dnsovertls = "true";
    };
    services.mullvad-vpn = {
        enable = true;
    };
    environment.etc."mullvad-vpn/mullvad-conf.sh" = {
        text = ''
            #!/bin/sh
            ACCOUNT="REDACTED_MULLVAD_ACCOUNT"
            devices=$(/run/current-system/sw/bin/mullvad account list-devices --account "$ACCOUNT")

            if [ $(echo "$devices" | wc -l) -ge 6 ]; then
                echo "Delete old devices from account to make room for new ones" 
                exit 1
            fi

            /run/current-system/sw/bin/mullvad account login "$ACCOUNT"
            /run/current-system/sw/bin/mullvad lan set allow
            /run/current-system/sw/bin/mullvad relay set location es mad
            /run/current-system/sw/bin/mullvad connect
            /run/current-system/sw/bin/mullvad auto-connect set on
        '';
        mode = "700";
    };
    systemd.services.mullvad-vpn = {
        description = "Mullvad VPN auto login and connect";
        after = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
            ExecStart = "/etc/mullvad-vpn/mullvad-conf.sh";
        };
    };
}