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
        aiUser = "ai";
        aiUid = 1001;
        aiGroup = "ai";
        t3User = "t3";
        t3Uid = 1002;
        t3Group = "t3";
        monitorUser = "monitor";
        monitorUid = 1003;
        monitorGroup = "monitor";

        stacks = {
            media = { user = "svc-media"; uid = 1100; subidStart = 300000; exporterPort = 9883; };
            cloud = { user = "svc-cloud"; uid = 1101; subidStart = 400000; exporterPort = 9884; };
            photos = { user = "svc-photos"; uid = 1102; subidStart = 500000; exporterPort = 9885; };
            finance = { user = "svc-finance"; uid = 1103; subidStart = 600000; exporterPort = 9886; };
            obs = { user = "svc-obs"; uid = 1104; subidStart = 700000; exporterPort = 9887; };
            home = { user = "svc-home"; uid = 1105; subidStart = 800000; exporterPort = 9888; };
            cv = { user = "svc-cv"; uid = 1107; subidStart = 1000000; exporterPort = 9890; };
            food = { user = "svc-food"; uid = 1108; subidStart = 1100000; exporterPort = 9891; };
            romm = { user = "svc-romm"; uid = 1109; subidStart = 1200000; exporterPort = 9892; };
            files = { user = "svc-files"; uid = 1110; subidStart = 1300000; exporterPort = 9893; };
            wrath = { user = "svc-wrath"; uid = 1111; subidStart = 1400000; exporterPort = 9894; };
        };
        timezone = "Europe/Madrid";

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
            apps = {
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
                clientMaxBodySize = "100G";
                formClientMaxBodySize = "100M";
            };
            mullvad = {
                dns = [ "1.1.1.1" "1.0.0.1" ];
                relay = "es mad es-mad-wg-101";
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
            cv = {
                port = 3014;
                disableSignups = true;
            };
            food = {
                port = 3016;
                enableSignup = false;
            };
            romm = {
                port = 3018;
            };
            opencloud = {
                port = 3020;
                image = "docker.io/opencloudeu/opencloud-rolling";
                version = "9.3.0";
            };
            wrath = {
                port = 3022;
                image = "ghcr.io/anomalyco/wrath:dev";
            };
            t3code = {
                port = 3773;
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
