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

    environment.etc."scripts/mullvad-conf.sh" = {
        source = ../scripts/mullvad-conf.sh;
        mode = "100";
    };

    systemd.services.mullvad-vpn = {
        description = "Mullvad VPN auto login and connect";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
            ExecStart = "/etc/scripts/mullvad-conf.sh";
        };
    };
}