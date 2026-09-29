# config.nix — public-safe configuration values
# Import this module in each host's module list in flake.nix.
# Access values via config.homelab.<key> in any module.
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
        timezone = "Europe/Madrid";

        dns = "example.com";
        acmeEmail = "admin@example.com";

        openssh = {
            authorizedKeys = [
                "ssh-ed25519 AAAA... user@host"
            ];
        };

        # Hosts
        hosts = {
            mac-mini = {
                ip = "192.0.2.1";
                hostName = "mac-mini";
            };
            server = {
                ip = "192.0.2.2";
                hostName = "server";
            };
            camera = {
                ip = "192.0.2.4";
            };
        };

        # WireGuard
        wireguard = {
            subnet = "10.100.0.0/24";
            macMiniIp = "10.100.0.1/24";
            macMiniAddress = "10.100.0.1";
            serverAddress = "10.100.0.5";
        };

        # SSH
        ssh = {
            listenAddress = "0.0.0.0";
        };

        # Paths
        paths = {
            data = {
                cold = "/storage";
                hot = "/var/lib/podman/data";
            };
            logs = "/var/log/podman";
            cache = "/var/cache/podman";
            config = "/var/lib/podman/config";
            containers = "/var/lib/podman-images";
        };

        # Offsite backups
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

        # Services
        services = {
            prometheus = {
                scrapeInterval = "30s";
                evaluationInterval = "15s";
            };
            mullvad = {
                dns = [ "1.1.1.1" "1.0.0.1" ];
                relay = "es";
            };
            llm = {
                ctxSize = 4096;
                batchSize = 512;
                threads = 4;
                nGpuLayers = 99;
            };
            openWebui = {
                adminEmail = "admin@example.com";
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
