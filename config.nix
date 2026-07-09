# config.nix — public-safe configuration values
# Import this module in each host's module list in flake.nix.
# Access values via config.homelab.<key> in any module.
{ ... }:

{
    homelab = {
        user = "server";
        userUid = 1000;
        timezone = "Europe/Madrid";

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
        };

        # SSH
        ssh = {
            listenAddress = "0.0.0.0";
        };

        # Paths
        paths = {
            data = {
                cold = "/storage";
                hot = "/home/server/data";
            };
            logs = "/home/server/logs";
            cache = "/home/server/cache";
            config = "/home/server/config";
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