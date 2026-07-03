{ config, lib, pkgs, ... }:

{
    # DNS Update Service
    environment.etc."scripts/dns_update.py" = {
        source = ../scripts/dns_update.py;
    };

    sops.secrets."cloudfare_api_key" = {};
    sops.templates."dns_update.py" = {
        content = builtins.replaceStrings
            [
                "@cloudfareApiKey@"
            ]
            [
                config.sops.placeholder."cloudfare_api_key"
            ]
            (builtins.readFile ../scripts/dns_update.py);
        mode = "0700";
        owner = "server";
    };

    systemd.services.dns-update = {
        enable = true;
        description = "example.com DNS update service";
        after = [ "network.service" ];
        path = [ pkgs.uv pkgs.python3 ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "${pkgs.uv}/bin/uv run --with requests --no-project ${config.sops.templates."dns_update.py".path} example.com finance.example.com office.example.com watch.example.com requests.example.com nextcloud.example.com ha.example.com";
        };
        wantedBy = [ "multi-user.target" ];
    };

    # Nginx Configuration
    networking.firewall.allowedTCPPorts = [ 80 443 ];
    networking.firewall.allowedUDPPorts = [ 51820 ];  # WireGuard

    security.acme = {
        acceptTerms = true;
        defaults.email = "admin@example.com";
    };

    services.nginx = {
        enable = true;
        recommendedOptimisation = true;
        recommendedGzipSettings = true;
        recommendedProxySettings = true;
        recommendedTlsSettings = true;

        commonHttpConfig = ''
            # Security headers
            add_header X-Content-Type-Options "nosniff" always;
            add_header X-XSS-Protection "1; mode=block" always;
            add_header Referrer-Policy "strict-origin-when-cross-origin" always;
            add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
            add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

            proxy_headers_hash_max_size 1024;
            proxy_headers_hash_bucket_size 128;
        '';

        # Minecraft Proxy Pass
        streamConfig = ''
            server {
                listen 0.0.0.0:25565;
                listen [::]:25565;
                proxy_pass 192.0.2.2:25565;
            }
            server {
                listen 0.0.0.0:25566;
                listen [::]:25566;
                proxy_pass 192.0.2.2:25566;
            }
        '';

        virtualHosts = {
            "example.com" = {
                serverName = "example.com";
                enableACME = true;
                forceSSL = true;
            };
            "jellyfin" = {
                serverName = "watch.example.com";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8096";
                    proxyWebsockets = true;
                };
            };
            "jellyseer" = {
                serverName = "requests.example.com";
                enableACME = true;
                forceSSL = true;
                locations."/".proxyPass = "http://192.0.2.2:5055";
            };
            "nextcloud" = {
                serverName = "nextcloud.example.com";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8091";
                    extraConfig = ''
                        client_max_body_size 100G;
                    '';
                };
            };
            "home-assistant" = {
                serverName = "ha.example.com";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8123";
                    proxyWebsockets = true;
                };
            };
            "onlyoffice" = {
                serverName = "office.example.com";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://192.0.2.2:8093";
                    proxyWebsockets = true;
                    extraConfig = ''
                        proxy_set_header X-Forwarded-Host $http_host;
                        client_max_body_size 100G;
                        proxy_connect_timeout 3600s;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                        proxy_buffering off;
                    '';
                };
            };
            "finance" = {
                serverName = "finance.example.com";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://192.0.2.2:3002";
                    proxyWebsockets = true;
                    extraConfig = ''
                        proxy_set_header X-Forwarded-Host $http_host;
                        client_max_body_size 100M;
                    '';
                };
            };
        };
    };
}
