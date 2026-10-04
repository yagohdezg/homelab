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

    sops.secrets."mullvad/account" = {};
    sops.templates."mullvad-conf.sh" = {
        content = builtins.replaceStrings
            [  "@account@" "@relay@" ]
            [
                config.sops.placeholder."mullvad/account"
                config.homelab.services.mullvad.relay
            ]
            (builtins.readFile ../scripts/mullvad-conf.sh);
        
        mode = "0555";
    };

    systemd.services.mullvad-vpn = {
        description = "Mullvad VPN auto login and connect";
        wantedBy = [ "multi-user.target" ];
        wants = [ "mullvad-daemon.service" "network-online.target" ];
        after = [ "mullvad-daemon.service" "network-online.target" ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # The script talks to the daemon over /run/mullvad-vpn, which the unit
            # above can still be creating: ordering alone lost that race on
            # 2026-10-04 and the login/connect never ran. Wait for the socket
            # (bounded, so a dead daemon fails the unit instead of hanging), then
            # retry the script if it exits non-zero.
            ExecStartPre = "${pkgs.coreutils}/bin/timeout 60 ${pkgs.bash}/bin/bash -c 'until [ -S /run/mullvad-vpn ]; do sleep 1; done'";
            ExecStart = "${pkgs.bash}/bin/bash ${config.sops.templates."mullvad-conf.sh".path}";
            Restart = "on-failure";
            RestartSec = 5;
        };
    };
}