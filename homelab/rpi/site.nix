{ config, lib, pkgs, ... }:

{
    # DNS Update Service
    environment.etc."scripts/dns_update.py" = {
        source = ../scripts/dns_update.py;
    };

    systemd.services.dns-update = {
        enable = true;
        description = "example.com DNS update service";
        after = [ "network.service" ];
        serviceConfig = {
            Type = "simple";
            ExecStart = "/run/current-system/sw/bin/python3 /etc/scripts/dns_update.py example.com";
        };
        wantedBy = [ "multi-user.target" ];
    };

    # Nginx Configuration
    networking.firewall.allowedTCPPorts = [
        80
        443
        8096
        33782
    ];

    security.acme = {
        acceptTerms = true;
        defaults.email = "admin@example.com";
    };

    services.nginx = {
        enable = true;
        virtualHosts = {
            "example.com" = {
                serverName = "example.com";
                enableACME = true;
                forceSSL = true;
            };
            "jellyfin" = {
                serverName = "example.com";
                enableACME = true;
                forceSSL = true;
                listen = [
                    {
                        addr = "[::]";
                        port = 33782;
                        ssl = true;
                    }
                    {
                        addr = "0.0.0.0";
                        port = 33782;
                        ssl = true;
                    }
                ];
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8096";
                    proxyWebsockets = true;
                    extraConfig = ''
                    proxy_pass_request_headers on;

                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto $scheme;
                    proxy_set_header X-Forwarded-Host $http_host;

                    proxy_set_header Upgrade $http_upgrade;
                    proxy_set_header Connection $http_connection;

                    proxy_buffering off;

                    add_header "Access-Control-Allow-Origin" "*";
                    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
                    '';
                };
            };
        };
    };
}