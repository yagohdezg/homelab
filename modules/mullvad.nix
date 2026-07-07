{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
        mullvad
        mullvad-vpn
        wireguard-tools
    ];
    networking.nameservers = config.homelab.services.mullvad.dns;
    networking.wireguard.enable = true;
    networking.firewall.checkReversePath = "loose";

    services.resolved = {
        enable = true;
        settings.Resolve = {
            DNSSEC = "true";
            Domains = [ "~." ];
            DNSOverTLS = "true";
            FallbackDNS = config.homelab.services.mullvad.dns;
        };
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