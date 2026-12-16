{ config, lib, pkgs, ... }:

let
    siteDns = config.homelab.dns;
    serverIp = config.homelab.wireguard.serverAddress;
    nginxCaps = config.homelab.services.nginx;
    pythonEnv = pkgs.python3.withPackages (ps: [ ps.requests ]);

    dnsSites = lib.unique (
        lib.filter (s: s != null && s != "localhost" && s != "_") (
            lib.mapAttrsToList (_: vh: vh.serverName) config.services.nginx.virtualHosts
        )
    );

    mkUpstream = port: {
        servers."${serverIp}:${toString port}" = {};
        extraConfig = "keepalive 32;";
    };

    wsKeepalive = ''
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $proxy_connection;
    '';

    httpKeepalive = ''
        proxy_set_header Connection "";
    '';

    authLimited = upstream: {
        proxyPass = "http://${upstream}";
        extraConfig = ''
            ${httpKeepalive}
            limit_req zone=auth burst=5 nodelay;
        '';
    };
in {
    sops.secrets."site/cloudfare_api_key" = {};

    sops.templates."cloudflare-dns.env" = {
        content = ''
            CLOUDFLARE_DNS_API_TOKEN=${config.sops.placeholder."site/cloudfare_api_key"}
        '';
        mode = "0400";
        owner = "root";
    };

    systemd.services.dns-update = {
        description = "Sync Cloudflare A records when public IP or vhosts change";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
            Type = "oneshot";
            DynamicUser = true;
            StateDirectory = "dns-update";
            EnvironmentFile = config.sops.templates."cloudflare-dns.env".path;
            ExecStart = lib.concatStringsSep " " ([
                "${pythonEnv}/bin/python"
                "${../scripts/dns_update.py}"
                "--ttl"
                (toString config.homelab.services.dnsUpdate.ttl)
                "--state-file"
                "/var/lib/dns-update/state.json"
            ] ++ dnsSites);
        };
    };

    systemd.timers.dns-update = {
        description = "Periodically check and update Cloudflare DNS records";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "5min";
        };
    };

    networking.firewall.allowedTCPPorts = [ 80 443 ];
    networking.firewall.allowedUDPPorts = [ 51820 ];
    networking.firewall.interfaces.wg0.allowedTCPPorts = [ 9113 ];

    services.prometheus.exporters.nginx = {
        enable = true;
        port = 9113;
        listenAddress = "0.0.0.0";
        scrapeUri = "http://127.0.0.1/nginx_status";
    };

    security.acme = {
        acceptTerms = true;
        defaults.email = config.homelab.acmeEmail;
        certs."${siteDns}" = {
            domain = siteDns;
            extraDomainNames = [ "*.${siteDns}" ];
            dnsProvider = "cloudflare";
            environmentFile = config.sops.templates."cloudflare-dns.env".path;
            group = config.services.nginx.group;
        };
    };

    services.nginx = {
        enable = true;
        statusPage = true;
        recommendedOptimisation = true;
        recommendedGzipSettings = true;
        recommendedProxySettings = true;
        recommendedTlsSettings = true;

        commonHttpConfig = ''
            add_header X-Content-Type-Options "nosniff" always;
            add_header Referrer-Policy "strict-origin-when-cross-origin" always;
            add_header Permissions-Policy "camera=(self), microphone=(self), geolocation=(self)" always;
            add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

            proxy_http_version 1.1;
            proxy_headers_hash_max_size 1024;
            proxy_headers_hash_bucket_size 128;

            limit_req_zone $binary_remote_addr zone=auth:10m rate=10r/m;
            limit_req_status 429;

            map $http_upgrade $proxy_connection {
                default upgrade;
                "" "";
            }
        '';

        upstreams = {
            jellyfin = mkUpstream 2000;
            jellyseerr = mkUpstream 2002;
            nextcloud = mkUpstream 3000;
            onlyoffice = mkUpstream 3001;
            open-webui = mkUpstream 3010;
            cv = mkUpstream 3014;
            food = mkUpstream 3016;
            romm = mkUpstream 3018;
            opencloud = {
                servers."${serverIp}:3020" = {};
                extraConfig = ''
                    keepalive 32;
                    keepalive_requests 100000;
                '';
            };
            finance = mkUpstream 4000;
            home-assistant = mkUpstream 5004;
            immich = mkUpstream 2283;
        };

        virtualHosts = {
            "_" = {
                serverName = "_";
                default = true;
                rejectSSL = true;
                locations."/".return = "444";
            };
            "${siteDns}" = {
                serverName = "${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
            };
            "jellyfin" = {
                serverName = "watch.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /Users/AuthenticateByName" = authLimited "jellyfin";
                locations."/" = {
                    proxyPass = "http://jellyfin";
                    extraConfig = ''
                        ${wsKeepalive}
                        proxy_buffering off;
                    '';
                };
            };
            "jellyseer" = {
                serverName = "requests.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /api/v1/auth/local" = authLimited "jellyseerr";
                locations."= /api/v1/auth/jellyfin" = authLimited "jellyseerr";
                locations."/" = {
                    proxyPass = "http://jellyseerr";
                    extraConfig = httpKeepalive;
                };
            };
            "nextcloud" = {
                serverName = "nextcloud.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /login" = authLimited "nextcloud";
                locations."/" = {
                    proxyPass = "http://nextcloud";
                    extraConfig = ''
                        ${httpKeepalive}
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
                        proxy_request_buffering off;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                    '';
                };
            };
            "home-assistant" = {
                serverName = "ha.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."/auth/login_flow" = authLimited "home-assistant";
                locations."/" = {
                    proxyPass = "http://home-assistant";
                    extraConfig = wsKeepalive;
                };
            };
            "immich" = {
                serverName = "photos.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /api/auth/login" = authLimited "immich";
                locations."/" = {
                    proxyPass = "http://immich";
                    extraConfig = ''
                        ${wsKeepalive}
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
                        proxy_request_buffering off;
                        proxy_read_timeout 600s;
                        proxy_send_timeout 600s;
                    '';
                };
            };
            "onlyoffice" = {
                serverName = "office.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://onlyoffice";
                    extraConfig = ''
                        ${wsKeepalive}
                        proxy_set_header X-Forwarded-Host $http_host;
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
                        proxy_connect_timeout 3600s;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                        proxy_buffering off;
                    '';
                };
            };
            "finance" = {
                serverName = "finance.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /sessions" = authLimited "finance";
                locations."/" = {
                    proxyPass = "http://finance";
                    extraConfig = ''
                        ${wsKeepalive}
                        proxy_set_header X-Forwarded-Host $http_host;
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                    '';
                };
            };
            "open-webui" = {
                serverName = "chat.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /api/v1/auths/signin" = authLimited "open-webui";
                locations."/" = {
                    proxyPass = "http://open-webui";
                    extraConfig = ''
                        ${wsKeepalive}
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                        proxy_buffering off;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                    '';
                };
            };
            "cv" = {
                serverName = "cv.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://cv";
                    extraConfig = ''
                        ${wsKeepalive}
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                    '';
                };
            };
            "food" = {
                serverName = "food.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /accounts/login/" = authLimited "food";
                locations."/" = {
                    proxyPass = "http://food";
                    extraConfig = ''
                        ${httpKeepalive}
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                    '';
                };
            };
            "opencloud" = {
                serverName = "files.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                extraConfig = ''
                    keepalive_requests 1000000;
                    keepalive_timeout 1d;
                '';
                locations."= /signin/v1/identifier/_/logon" = authLimited "opencloud";
                locations."/" = {
                    proxyPass = "http://opencloud";
                    extraConfig = ''
                        ${wsKeepalive}
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
                        proxy_request_buffering off;
                        proxy_buffering off;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                    '';
                };
            };
            "romm" = {
                serverName = "games.${siteDns}";
                useACMEHost = siteDns;
                forceSSL = true;
                locations."= /api/login" = authLimited "romm";
                locations."/" = {
                    proxyPass = "http://romm";
                    extraConfig = ''
                        ${wsKeepalive}
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
                        proxy_request_buffering off;
                        proxy_read_timeout 600s;
                        proxy_send_timeout 600s;
                    '';
                };
            };
        };
    };
}
