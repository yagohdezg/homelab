{ config, lib, pkgs, ... }:

let
    siteDns = config.homelab.dns;
    serverIp = config.homelab.wireguard.serverAddress;
in {
    # DNS Update Service
    environment.etc."scripts/dns_update.py" = {
        source = ../scripts/dns_update.py;
    };

    sops.secrets."site/cloudfare_api_key" = {};
    sops.templates."dns_update.py" = {
        content = builtins.replaceStrings
            [
                "@cloudfareApiKey@"
            ]
            [
                config.sops.placeholder."site/cloudfare_api_key"
            ]
            (builtins.readFile ../scripts/dns_update.py);
        mode = "0700";
        owner = "server";
    };

    systemd.services.dns-update = {
        enable = true;
        description = "DNS update service";
        after = [ "network.service" ];
        path = [ pkgs.uv pkgs.python3 ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "${pkgs.uv}/bin/uv run --with requests --no-project ${config.sops.templates."dns_update.py".path} ${siteDns} finance.${siteDns} office.${siteDns} watch.${siteDns} requests.${siteDns} nextcloud.${siteDns} ha.${siteDns} photos.${siteDns}";
        };
        wantedBy = [ "multi-user.target" ];
    };

    # Nginx Configuration
    networking.firewall.allowedTCPPorts = [ 80 443 ];
    networking.firewall.allowedUDPPorts = [ 51820 ];  # WireGuard

    security.acme = {
        acceptTerms = true;
        defaults.email = config.homelab.acmeEmail;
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
        # streamConfig = ''
        #     server {
        #         listen 0.0.0.0:25565;
        #         listen [::]:25565;
        #         proxy_pass ${serverIp}:25565;
        #     }
        #     server {
        #         listen 0.0.0.0:25566;
        #         listen [::]:25566;
        #         proxy_pass ${serverIp}:25566;
        #     }
        # '';

        virtualHosts = {
            "${siteDns}" = {
                serverName = "${siteDns}";
                enableACME = true;
                forceSSL = true;
            };
            "jellyfin" = {
                serverName = "watch.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:2000";
                    proxyWebsockets = true;
                };
            };
            "jellyseer" = {
                serverName = "requests.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/".proxyPass = "http://${serverIp}:2002";
            };
            "nextcloud" = {
                serverName = "nextcloud.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:3000";
                    extraConfig = ''
                        client_max_body_size 100G;
                    '';
                };
            };
            "home-assistant" = {
                serverName = "ha.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:5004";
                    proxyWebsockets = true;
                };
            };
            "immich" = {
                serverName = "photos.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:2283";
                    proxyWebsockets = true;
                    extraConfig = ''
                        client_max_body_size 50000M;
                        proxy_request_buffering off;
                        proxy_read_timeout 600s;
                        proxy_send_timeout 600s;
                    '';
                };
            };
            "onlyoffice" = {
                serverName = "office.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:3001";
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
                serverName = "finance.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:4000";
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
