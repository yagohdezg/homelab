{ config, lib, pkgs, ... }:

let
    siteDns = config.homelab.dns;
    serverIp = config.homelab.wireguard.serverAddress;
    nginxCaps = config.homelab.services.nginx;
in {
    sops.secrets."site/cloudfare_api_key" = {};
    sops.templates."dns_update.py" = {
        content = builtins.replaceStrings
            [
                "@cloudfareApiKey@"
                "@dnsTtl@"
                "@dnsInterval@"
                "@dnsRetries@"
                "@dnsFailSleep@"
            ]
            [
                config.sops.placeholder."site/cloudfare_api_key"
                (toString config.homelab.services.dnsUpdate.ttl)
                (toString config.homelab.services.dnsUpdate.interval)
                (toString config.homelab.services.dnsUpdate.retries)
                (toString config.homelab.services.dnsUpdate.failSleep)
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
            ExecStart = "${pkgs.uv}/bin/uv run --with requests --no-project ${config.sops.templates."dns_update.py".path} ${siteDns} finance.${siteDns} office.${siteDns} watch.${siteDns} requests.${siteDns} nextcloud.${siteDns} ha.${siteDns} photos.${siteDns} chat.${siteDns} libre.${siteDns} llm.${siteDns} vert.${siteDns} cv.${siteDns} admin.libre.${siteDns} gmail.${siteDns}";
        };
        wantedBy = [ "multi-user.target" ];
    };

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

            # The public /api/ endpoint is scanned continuously (/.env,
            # /proc/self/environ, ...). The real UI opens one socket.io
            # connection plus a few calls, so cap requests per IP.
            limit_req_zone $binary_remote_addr zone=vert_api:10m rate=5r/s;
            limit_req_status 429;
        '';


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
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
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
                        client_max_body_size ${nginxCaps.clientMaxBodySize};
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
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:4000";
                    proxyWebsockets = true;
                    extraConfig = ''
                        proxy_set_header X-Forwarded-Host $http_host;
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                    '';
                };
            };
            "open-webui" = {
                serverName = "chat.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:3010";
                    proxyWebsockets = true;
                    extraConfig = ''
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                    '';
                };
            };
            "librechat" = {
                serverName = "libre.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:3013";
                    proxyWebsockets = true;
                    extraConfig = ''
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                        # Answers stream over SSE; do not buffer them at the edge.
                        proxy_buffering off;
                        proxy_read_timeout 3600s;
                        proxy_send_timeout 3600s;
                    '';
                };
            };
            # LibreChat admin panel (ClickHouse). Admin surface, so the same
            # WireGuard/LAN scoping as the LiteLLM admin UI.
            "librechat-admin" = {
                serverName = "admin.libre.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:3015";
                    proxyWebsockets = true;
                    extraConfig = ''
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                        allow 10.100.0.0/24;
                        allow 192.0.2.0/24;
                        deny all;
                    '';
                };
            };
            # LiteLLM: /v1 is public so any user's browser can use their own
            # virtual key via an Open WebUI Direct Connection. Everything else
            # (Admin UI, /key, /user, /team, /budget, /model, ...) is WireGuard-only.
            "litellm" = {
                serverName = "llm.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations = {
                    "/v1/" = {
                        proxyPass = "http://${serverIp}:3011";
                        proxyWebsockets = true;
                        extraConfig = ''
                            client_max_body_size ${nginxCaps.formClientMaxBodySize};
                            proxy_read_timeout 3600s;
                            proxy_send_timeout 3600s;
                        '';
                    };
                    "/health" = {
                        proxyPass = "http://${serverIp}:3011";
                    };
                    "/" = {
                        proxyPass = "http://${serverIp}:3011";
                        proxyWebsockets = true;
                        extraConfig = ''
                            # Admin UI + management routes: VPN and LAN only.
                            # (A VPN client with split tunnelling reaches the
                            # public hostname via the LAN gateway, so 192.0.2.0/24
                            # is needed too; drop it if you only ever use the
                            # 10.100.0.5:<port> URL.)
                            allow 10.100.0.0/24;
                            allow 192.0.2.0/24;
                            deny all;
                        '';
                    };
                };
            };
            "cv" = {
                serverName = "cv.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                    proxyPass = "http://${serverIp}:3014";
                    proxyWebsockets = true;
                    extraConfig = ''
                        client_max_body_size ${nginxCaps.formClientMaxBodySize};
                    '';
                };
            };
            # Per-user Gmail MCP (services/gmail-mcp). Only the OAuth routes are
            # exposed at the edge; LibreChat reaches /mcp directly over the "ai"
            # network, so the MCP endpoint stays off the public hostname.
            "gmail-mcp" = {
                serverName = "gmail.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations = {
                    # Browser-facing OAuth: LibreChat opens /authorize and Google
                    # redirects back to /oauth/callback. Everything else (the MCP
                    # endpoint, token exchange, registration) stays internal.
                    "/authorize" = {
                        proxyPass = "http://${serverIp}:3016";
                    };
                    "/oauth/" = {
                        proxyPass = "http://${serverIp}:3016";
                    };
                    "/healthz" = {
                        proxyPass = "http://${serverIp}:3016";
                    };
                    "/" = {
                        return = "404";
                    };
                };
            };
            "vert" = {
                serverName = "vert.${siteDns}";
                enableACME = true;
                forceSSL = true;
                locations = {
                    "/api/" = {
                        proxyPass = "http://${serverIp}:24153";
                        proxyWebsockets = true;
                        extraConfig = ''
                            # Videos are uploaded whole, so do not buffer them
                            # to disk on the edge host and do not cap the size.
                            client_max_body_size 0;
                            limit_req zone=vert_api burst=20 nodelay;
                            proxy_request_buffering off;
                            proxy_read_timeout 3600s;
                            proxy_send_timeout 3600s;
                        '';
                    };
                    "/" = {
                        proxyPass = "http://${serverIp}:3012";
                        extraConfig = ''
                            # Static UI bundle, no uploads: keep the default tiny.
                            client_max_body_size 10M;
                        '';
                    };
                };
            };
        };
    };
}
