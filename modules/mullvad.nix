{ config, lib, pkgs, ... }:

let
    cfg = config.homelab.services.mullvad;
in {
    environment.systemPackages = with pkgs; [
        mullvad
        mullvad-vpn
        wireguard-tools
    ];
    networking.nameservers = cfg.dns;
    networking.wireguard.enable = true;
    networking.firewall.checkReversePath = "loose";

    services.resolved = {
        enable = true;
        settings.Resolve = {
            DNSSEC = "true";
            Domains = [ "~." ];
            DNSOverTLS = "true";
            FallbackDNS = cfg.dns;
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