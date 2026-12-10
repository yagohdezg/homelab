{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;

    wgInterface = "wg0";

    dnsPort = 53;
    webPort = cfg.services.pihole.webPort;
in {
    services.pihole-ftl.piholePackage = pkgs.pihole.overrideAttrs (old: {
        passthru = old.passthru // {
            src = { tag = "v${old.version}"; src = { tag = "v${old.version}"; }; };
        };
    });

    services.pihole-ftl = {
        enable = true;

        settings.dns = {
            listeningMode = "NONE";
            upstreams = cfg.services.pihole.upstreams;
        };

        settings.misc.dnsmasq_lines = [
            "bind-dynamic"
            "interface=${wgInterface}"
            "listen-address=127.0.0.1"
        ];

        settings.webserver.acl = "+127.0.0.1,+[::1],+${cfg.wireguard.subnet}";

        lists = [
            {
                url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
                description = "StevenBlack unified adlist";
            }
            {
                url = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/pro.txt";
                description = "hagezi Pro";
            }
            {
                url = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/popupads.txt";
                description = "hagezi popup ads";
            }
            {
                url = "https://big.oisd.nl";
                description = "OISD big";
            }
            {
                url = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/doh.txt";
                description = "hagezi DoH bypass";
            }
        ];
    };

    services.pihole-web = {
        enable = true;
        ports = [ webPort ];
    };

    systemd.services.pihole-gravity-reload = {
        wantedBy = [ "multi-user.target" ];
        requires = [ "pihole-ftl-setup.service" ];
        after = [ "pihole-ftl-setup.service" ];
        partOf = [ "pihole-ftl-setup.service" ];
        path = [ pkgs.procps pkgs.systemd ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
        };
        script = ''
            kill -s SIGRTMIN "$(systemctl show --property MainPID --value pihole-ftl.service)"
        '';
    };

    systemd.services.prometheus-pihole-exporter = {
        description = "Prometheus Pi-hole v6 Exporter";
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" "pihole-ftl.service" ];
        wants = [ "pihole-ftl.service" ];
        environment = {
            BIND = "0.0.0.0";
            PORT = "9617";
            PIHOLE_URL = "http://127.0.0.1:${toString webPort}";
        };
        serviceConfig = {
            Type = "simple";
            DynamicUser = true;
            ExecStart = "${pkgs.python3}/bin/python3 ${../scripts/pihole-exporter.py}";
            Restart = "on-failure";
            RestartSec = 5;
            PrivateTmp = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
        };
    };

    networking.firewall.interfaces."${wgInterface}" = {
        allowedTCPPorts = [ dnsPort webPort 9617 ];
        allowedUDPPorts = [ dnsPort ];
    };
}
