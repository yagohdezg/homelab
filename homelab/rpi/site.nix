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
        path = [ pkgs.uv pkgs.python3 ];
        serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.uv}/bin/uv run --with requests --no-project /etc/scripts/dns_update.py example.com office.example.com";
        };
        wantedBy = [ "multi-user.target" ];
    };

    # Nginx Configuration
    networking.firewall.allowedTCPPorts = [
        80
        443
        33782
        33783
        33784
        33785
    ] ++ (pkgs.lib.range 25565 25570);

    security.acme = {
        acceptTerms = true;
        defaults.email = "admin@example.com";
    };

    services.nginx = {
        enable = true;
        clientMaxBodySize = "100G";

        # Minecraft Proxy Pass
        streamConfig = ''
            server {
                listen 0.0.0.0:25565;
                listen [::]:25565;
                proxy_pass 192.0.2.2:25565;  # wherever your MC server listens
            }
            server {
                listen 0.0.0.0:25566;
                listen [::]:25566;
                proxy_pass 192.0.2.2:25566;  # wherever your MC server listens
            }
        '';
        # let
        # # Function to create a server block for a specific port
        # mkMcProxy = port: ''
        #     server {
        #         listen 0.0.0.0:${toString port};
        #         listen [::]:${toString port};
        #         proxy_pass 192.0.2.2:${toString port};
        #     }
        # '';
        # in builtins.concatStringsSep "\n" (
        #     map mkMcProxy (pkgs.lib.range 25565 25570)
        # );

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
                    # IPv6
                    { addr = "[::]"; port = 33782; ssl = true; }

                    # IPv4
                    { addr = "0.0.0.0"; port = 33782; ssl = true; }
                ];
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8096";
                    proxyWebsockets = true;
                };
            };
            "nextcloud" = {
                serverName = "example.com";
                enableACME = true;
                forceSSL = true;
                listen = [
                    # IPv4
                    { addr = "0.0.0.0"; port = 33783; ssl = true; }
                ];
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8091";
                    proxyWebsockets = true;
                    extraConfig = ''
                        proxy_pass_request_headers on;
                        proxy_set_header Host $host;

                        proxy_set_header X-Real-IP $remote_addr;
                        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                        proxy_set_header X-Forwarded-Proto $scheme;
                        proxy_set_header X-Forwarded-Host $http_host;

                        # Disable buffering when the nginx proxy gets very resource heavy upon streaming
                        proxy_buffering off;
                        add_header "Access-Control-Allow-Origin" "*";
                        add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
                    '';
                };
            };
            "home-assistant" = {
                serverName = "example.com";
                enableACME = true;
                forceSSL = true;
                listen = [
                    # IPv4
                    { addr = "0.0.0.0"; port = 33784; ssl = true; }
                ];
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8123";
                    proxyWebsockets = true;
                };
            };
            "onlyoffice" = {
                serverName = "office.example.com";
                enableACME = true;
                forceSSL = true;
                listen = [
                    { addr = "0.0.0.0"; port = 33785; ssl = true; }
                ];
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8093";
                    proxyWebsockets = true;
                    extraConfig = ''
                        proxy_set_header Upgrade $http_upgrade;
                        proxy_set_header Host $host;
                        proxy_set_header X-Real-IP $remote_addr;
                        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                        proxy_set_header X-Forwarded-Proto $scheme;
                        proxy_set_header X-Forwarded-Host $http_host;
                        client_max_body_size 100G;
                        proxy_connect_timeout 3600s;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                        proxy_buffering off;
                        add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
                    '';
                };
            };
        };
    };
}