# Public-safe values only: secrets go in secrets.yaml (see SECURITY.md §6).
{ lib, ... }:

{
    options.homelab = lib.mkOption {
        type = lib.types.attrs;
        default = { };
        description = "Central homelab configuration values.";
    };

    config.homelab = {
        user = "server";
        userUid = 1000;
        # Dedicated unprivileged user for the whole AI stack (Open WebUI,
        # LiteLLM, SearXNG, Open Terminal). Rootless podman maps container root
        # to the *host user* running podman, so isolating the stack here means a
        # container escape lands as `ai`, not as `server`.
        aiUser = "ai";
        aiUid = 1001;
        aiGroup = "ai";

        # One unprivileged user per trust domain. Subid ranges must not overlap:
        # server owns 100000-165535, ai 200000-265535.
        stacks = {
            media = { user = "svc-media"; uid = 1100; subidStart = 300000; exporterPort = 9883; };
            cloud = { user = "svc-cloud"; uid = 1101; subidStart = 400000; exporterPort = 9884; };
            photos = { user = "svc-photos"; uid = 1102; subidStart = 500000; exporterPort = 9885; };
            finance = { user = "svc-finance"; uid = 1103; subidStart = 600000; exporterPort = 9886; };
            obs = { user = "svc-obs"; uid = 1104; subidStart = 700000; exporterPort = 9887; };
            home = { user = "svc-home"; uid = 1105; subidStart = 800000; exporterPort = 9888; };
            vert = { user = "svc-vert"; uid = 1106; subidStart = 900000; exporterPort = 9889; };
            cv = { user = "svc-cv"; uid = 1107; subidStart = 1000000; exporterPort = 9890; };
        };
        timezone = "Europe/Madrid";

        dns = "example.com";
        acmeEmail = "admin@example.com";

        openssh = {
            authorizedKeys = [
                "ssh-ed25519 AAAA... user@host"
            ];
        };

        hosts = {
            mac-mini = {
                # Live dependency, keep pinned with a DHCP reservation: the
                # server resolves its WireGuard hub endpoint from this value via
                # networking.hosts (see modules/wireguard.nix).
                ip = "192.0.2.1";
                hostName = "mac-mini";
            };
            # No `server` entry: nothing targets the server's LAN address, every
            # cross-host hop goes over WireGuard or the public hostname.
            camera = {
                ip = "192.0.2.4";
            };
        };

        wireguard = {
            subnet = "10.100.0.0/24";
            macMiniIp = "10.100.0.1/24";
            macMiniAddress = "10.100.0.1";
            serverAddress = "10.100.0.5";
            # Clients the hub accepts. `address` is the tunnel address and
            # becomes the peer's /32 allowed IP; the hub itself is 10.100.0.1.
            # Public keys are not secret, they only identify a peer.
            peers = [
                { address = "10.100.0.2"; publicKey = "REDACTED_WG_PUBLIC_KEY"; }
                { address = "10.100.0.3"; publicKey = "REDACTED_WG_PUBLIC_KEY"; }
                { address = "10.100.0.4"; publicKey = "REDACTED_WG_PUBLIC_KEY"; }
                { address = "10.100.0.5"; publicKey = "REDACTED_WG_PUBLIC_KEY"; }
                { address = "10.100.0.6"; publicKey = "REDACTED_WG_PUBLIC_KEY"; }
            ];
        };

        ssh = {
            listenAddress = "0.0.0.0";
        };

        paths = {
            data = {
                cold = "/storage";
                hot = "/var/lib/podman/data";
            };
            logs = "/var/log/podman";
            cache = "/var/cache/podman";
            config = "/var/lib/podman/config";
        };

        backup = {
            immich = {
                retention = {
                    daily = 7;
                    weekly = 4;
                    monthly = 6;
                };
            };
            nextcloud = {
                retention = {
                    daily = 7;
                    weekly = 4;
                    monthly = 6;
                };
            };
        };

        services = {
            prometheus = {
                scrapeInterval = "30s";
                scrapeTimeout = "15s";
                evaluationInterval = "15s";
            };
            nginx = {
                # Body cap for proxied uploads that can legitimately be huge
                # (nextcloud attachments, onlyoffice documents, immich originals).
                clientMaxBodySize = "100G";
                # Body cap for form-based apps, where a big body is abuse.
                formClientMaxBodySize = "100M";
            };
            mullvad = {
                dns = [ "1.1.1.1" "1.0.0.1" ];
                relay = "es";
            };
            pihole = {
                upstreams = [ "1.1.1.1" "1.0.0.1" ];
                webPort = 3080;
            };
            llm = {
                ctxSize = 4096;
                batchSize = 512;
                threads = 4;
                nGpuLayers = 99;
            };
            minecraft = {
                initMemory = "12G";
                maxMemory = "12G";
            };
            openWebui = {
                adminEmail = "admin@example.com";
            };
            codeapi = {
                # JWT contract shared by LibreChat (mints) and the Code
                # Interpreter API (verifies). `kid` must match the signing key
                # in sops (codeapi/jwt_private_jwk / codeapi/jwt_public_jwks);
                # changing it without reissuing that key breaks the handshake.
                jwt = {
                    kid = "lc-codeapi-2026-05";
                    issuer = "librechat";
                    audience = "codeapi";
                    algorithm = "EdDSA";
                    tenantId = "legacy";
                };
            };
            cv = {
                # Reactive Resume: proxied by nginx as cv.<dns>. Flip
                # disableSignups once the first account exists.
                port = 3014;
                disableSignups = false;
            };
            observability = {
                retention = "365d";
            };
            dnsUpdate = {
                ttl = 120;
                interval = 180;
                retries = 5;
                failSleep = 300;
            };
        };
    };
}
