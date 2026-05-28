{ config, lib, pkgs, ... }:

{
    environment.systemPackages = with pkgs; [
        mullvad
        mullvad-vpn
        wireguard-tools
    ];
    networking.nameservers = [ "1.1.1.1" "1.0.0.1" ];
    networking.wireguard.enable = true;
    networking.firewall.checkReversePath = "loose";

    systemd.services.mullvad-rotate = {
        description = "Reconnect Mullvad VPN";
        serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.mullvad-vpn}/bin/mullvad reconnect";
        };
    };

    systemd.timers.mullvad-rotate = {
        wantedBy = [ "timers.target" ];
            timerConfig = {
            OnCalendar = "00/08:00:00";
            Persistent = true;
            Unit = "mullvad-rotate.service";
        };
    };

    services.resolved = {
        enable = true;
        settings.Resolve = {
            DNSSEC = "true";
            Domains = [ "~." ];
            DNSOverTLS = "true";
            FallbackDNS = [ "1.1.1.1" "1.0.0.1" ];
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