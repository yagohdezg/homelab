{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;

    # Internal network of the AI stack, defined once in modules/open-webui.nix.
    aiNet = "ai";

    projectName = "codeapi";

    # Pinned by the immutable commit tag: upstream publishes only sha-<commit>
    # tags plus a moving `main`, and the images are linux/amd64 only.
    codeapiCommit = "a62d69e05a4541ac9a20722ac7ff3fcfecb6ed24";
    codeapiTag = "sha-${codeapiCommit}";
    image = component: "ghcr.io/librechat-ai/code-interpreter-${component}:${codeapiTag}";

    apiName = "${projectName}-api";
    workerName = "${projectName}-worker";
    sandboxName = "${projectName}-sandbox-runner";
    gatewayName = "${projectName}-egress-gateway";
    toolCallName = "${projectName}-tool-call-server";
    fileServerName = "${projectName}-file-server";
    redisName = "${projectName}-redis";
    s3Name = "${projectName}-s3";

    # Named podman volumes, not host directories: systemd-tmpfiles refuses to
    # create an ai-owned path below the server-owned /var/lib/podman/data
    # ("unsafe path transition"), and podman creates named volumes itself.
    s3Volume = "${projectName}-s3";
    redisVolume = "${projectName}-redis";
    packageVolume = "${projectName}-pkgs";

    # The sandbox image cannot execute code as published: the launcher drops
    # SANDBOX_PIPE_ADDON from the guest environment (launcher/src/main.rs,
    # is_allowed_guest_env_key) and its allowlist has no entry for it, so the
    # sandbox API falls back to <app>/.build/anonymous-pipes.node, which the
    # image does not ship. It also pip-installs pytesseract but ships no
    # tesseract binary, and hardened mode gives it no egress to add one. Rebuild
    # it from source with both fixes; every other component uses the published
    # image.
    sandboxImage = "localhost/${projectName}-sandbox-runner:patched";
    # Upstream's Dockerfile uses short image names (buildpack-deps, node, fedora,
    # oven/bun); rootless podman has no unqualified-search registry by default.
    sandboxRegistries = pkgs.writeText "${projectName}-build-registries.conf" ''
        unqualified-search-registries = ["docker.io"]
    '';

    # Upstream source at the same commit as the published images. fetchFromGitHub
    # is a fixed-output derivation, so a switch never reaches GitHub and the
    # build context is byte-identical on every host.
    sandboxSrc = pkgs.fetchFromGitHub {
        owner = "LibreChat-AI";
        repo = "code-interpreter";
        rev = codeapiCommit;
        hash = "sha256-KFZbzClfzD0kpFpIag2DQLU/+u0PYwItCbTFIj8MmzU=";
    };

    # Apply the sandbox fixes in a derivation rather than a boot-time script, so
    # the context is reproducible and a drifting upstream Dockerfile fails here
    # instead of leaving a sandbox that silently cannot run code.
    sandboxSrcPatched = pkgs.runCommand "${projectName}-sandbox-src" { } ''
        cp -r ${sandboxSrc} $out
        chmod -R u+w $out
        dockerfile=$out/api/Dockerfile
        # OCR engine, in the same stage that builds the runtime packages.
        sed -i 's|^RUN bun run build$|RUN apt-get update \&\& apt-get install -y --no-install-recommends tesseract-ocr tesseract-ocr-eng tesseract-ocr-spa \&\& rm -rf /var/lib/apt/lists/*\nRUN bun run build|' "$dockerfile"
        grep -q 'tesseract-ocr' "$dockerfile" || { echo "tesseract patch did not apply" >&2; exit 1; }
        # Ship the addon where the guest actually looks for it.
        sed -i 's|^RUN bun run build$|RUN bun run build \&\& cp /usr/local/lib/anonymous-pipes.node /sandbox_api/.build/anonymous-pipes.node|' "$dockerfile"
        grep -q 'anonymous-pipes.node /sandbox_api/.build/' "$dockerfile" || { echo "sandbox Dockerfile patch did not apply" >&2; exit 1; }
    '';

    # S3 access key and bucket for the file server. The matching secret lives in
    # sops as codeapi/minio_root_password (the name predates the switch from
    # MinIO to SeaweedFS).
    s3AccessKey = "codeapi";
    s3Bucket = "codeapi";

    # JWT contract, shared with LibreChat. LibreChat mints per-user EdDSA
    # tokens; this side verifies them with the public JWKS. Defined in
    # config.homelab.services.codeapi.jwt so both modules cannot drift.
    jwt = cfg.services.codeapi.jwt;

    internalEnv = config.sops.templates."codeapi-internal.env".path;

    unitNames = map (n: "${n}.service") [
        redisName
        s3Name
        fileServerName
        toolCallName
        gatewayName
        sandboxName
        apiName
        workerName
    ];

    # Bound restart churn: a container that keeps crashing should end up failed
    # and visible instead of hot-looping forever. quadlet-nix defaults to 3
    # restarts per 600s; allow more for the transient startup races the units
    # below document (the S3 store answers before its buckets exist), then stop.
    startLimit = {
        StartLimitIntervalSec = 600;
        StartLimitBurst = 10;
    };

    # Health probes run inside the container with bun: the app images are
    # bun-based and ship no curl/wget. No HealthOnFailure is set, so an
    # unhealthy container is reported by podman but not killed.
    healthCheck = port: path: {
        HealthCmd = "CMD-SHELL bun -e 'fetch(\"http://127.0.0.1:${toString port}${path}\").then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))'";
        HealthInterval = "30s";
        HealthTimeout = "10s";
        HealthRetries = "3";
        HealthStartPeriod = "30s";
    };
in {
    # Heavy: builds nsjail, the Python runtime, the language package set and the
    # baked guest rootfs image. Restart on failure so a transient network error
    # does not leave the sandbox without an image.
    virtualisation.quadlet.builds."${projectName}-sandbox" = {
        uid = cfg.aiUid;
        buildConfig = {
            ImageTag = sandboxImage;
            SetWorkingDirectory = "${sandboxSrcPatched}";
            PodmanArgs = [
                "--file=api/Dockerfile"
                "--target=sandbox-runner-true"
                "--format=docker"
                "--registries-conf=${sandboxRegistries}"
            ];
        };
        serviceConfig = {
            TimeoutStartSec = 5400;
            Restart = "on-failure";
            RestartSec = 60;
            # A rebuilt image does not restart the container that uses it: the
            # unit is already active and `start` is a no-op. Restart it here so
            # a new image actually takes effect.
            ExecStartPost = "-${pkgs.systemd}/bin/systemctl --user restart --no-block ${sandboxName}.service";
        };
    };

    # quadlet-nix writes these units into the `ai` user manager, and a switch does
    # not start units that did not exist in the previous generation: they end up
    # loaded but inactive, so no container is ever created. `start` is a no-op for
    # a unit that is already running. The `-` prefix tolerates the manager being
    # down (at boot this runs before user@<uid>.service exists).
    systemd.services."${projectName}-units" = {
        description = "Start the Code Interpreter containers in the ${cfg.aiUser} user manager";
        before = [ "user@${toString cfg.aiUid}.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # Reload first: the manager may not have seen the new unit files yet.
            # The build runs for many minutes; --no-block keeps the switch short,
            # and the sandbox container waits on it through its own After=.
            ExecStart = [
                "-${pkgs.systemd}/bin/systemctl --user -M ${cfg.aiUser}@ daemon-reload"
                "-${pkgs.systemd}/bin/systemctl --user -M ${cfg.aiUser}@ start --no-block ${projectName}-sandbox-build.service"
                "-${pkgs.systemd}/bin/systemctl --user -M ${cfg.aiUser}@ start --no-block ${lib.concatStringsSep " " unitNames}"
            ];
        };
    };

    # sops-nix replaces rendered files by rename, so a running container keeps its
    # old environment. Registered as the restart target of every template below.
    systemd.services."${projectName}-config-restart" = {
        description = "Restart the Code Interpreter containers after a rendered secret changed";
        before = [ "user@${toString cfg.aiUid}.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # `restart` also starts an inactive unit, unlike `try-restart`.
            ExecStart = [
                "-${pkgs.systemd}/bin/systemctl --user -M ${cfg.aiUser}@ daemon-reload"
                "-${pkgs.systemd}/bin/systemctl --user -M ${cfg.aiUser}@ restart --no-block ${lib.concatStringsSep " " unitNames}"
            ];
        };
    };

    # No secret is written into an Environment= literal: the shared values go
    # through one rendered env file and the per-service extras through their own.
    sops.secrets."codeapi/internal_service_token" = {};
    sops.secrets."codeapi/bridge_token" = {};
    sops.secrets."codeapi/egress_grant_secret" = {};
    sops.secrets."codeapi/redis_password" = {};
    sops.secrets."codeapi/minio_root_password" = {};
    sops.secrets."codeapi/jwt_public_jwks" = {};
    sops.secrets."codeapi/jwt_private_jwk" = {};
    sops.secrets."codeapi/execution_manifest_private_key" = {};
    sops.secrets."codeapi/execution_manifest_public_key" = {};

    sops.templates."codeapi-internal.env" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [
                "@internalServiceToken@"
                "@bridgeToken@"
                "@redisPassword@"
                "@minioAccessKey@"
                "@minioSecretKey@"
            ]
            [
                config.sops.placeholder."codeapi/internal_service_token"
                config.sops.placeholder."codeapi/bridge_token"
                config.sops.placeholder."codeapi/redis_password"
                s3AccessKey
                config.sops.placeholder."codeapi/minio_root_password"
            ]
            ''
                CODEAPI_INTERNAL_SERVICE_TOKEN=@internalServiceToken@
                CODEAPI_BRIDGE_TOKEN=@bridgeToken@
                REDIS_PASSWORD=@redisPassword@
                MINIO_ACCESS_KEY=@minioAccessKey@
                MINIO_SECRET_KEY=@minioSecretKey@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    # Only the egress gateway may hold this: the API and worker refuse to start
    # in hardened mode when CODEAPI_EGRESS_GRANT_SECRET is set
    # (service/src/secure-startup.ts:50-55,88-95).
    sops.templates."codeapi-gateway.env" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [ "@egressGrantSecret@" ]
            [ config.sops.placeholder."codeapi/egress_grant_secret" ]
            ''
                CODEAPI_EGRESS_GRANT_SECRET=@egressGrantSecret@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    # Redis gets a config file instead of an env file: its password is needed on
    # the command line, and an Exec= literal would put the secret in the unit.
    sops.templates."codeapi-redis.conf" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [ "@redisPassword@" ]
            [ config.sops.placeholder."codeapi/redis_password" ]
            ''
                requirepass @redisPassword@
                appendonly yes
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    # SeaweedFS reads its S3 identities from a JSON file, so the file server's
    # credentials are also the store's credentials instead of an open endpoint.
    sops.templates."codeapi-s3.json" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [ "@accessKey@" "@secretKey@" ]
            [
                s3AccessKey
                config.sops.placeholder."codeapi/minio_root_password"
            ]
            ''
                {
                  "identities": [
                    {
                      "name": "codeapi",
                      "credentials": [
                        { "accessKey": "@accessKey@", "secretKey": "@secretKey@" }
                      ],
                      "actions": ["Admin", "Read", "Write", "List", "Tagging"]
                    }
                  ]
                }
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    sops.templates."codeapi-api.env" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [ "@jwtJwks@" ]
            [ config.sops.placeholder."codeapi/jwt_public_jwks" ]
            ''
                CODEAPI_JWT_JWKS_JSON=@jwtJwks@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    # The manifest public key is not a secret, but it is generated together with
    # its private half, so it stays in the same place.
    sops.templates."codeapi-sandbox.env" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [ "@manifestPublicKey@" ]
            [ config.sops.placeholder."codeapi/execution_manifest_public_key" ]
            ''
                SANDBOX_EXECUTION_MANIFEST_PUBLIC_KEY=@manifestPublicKey@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    sops.templates."codeapi-worker.env" = {
        restartUnits = [ "${projectName}-config-restart.service" ];
        content = builtins.replaceStrings
            [ "@manifestPrivateKey@" ]
            [ config.sops.placeholder."codeapi/execution_manifest_private_key" ]
            ''
                CODEAPI_EXECUTION_MANIFEST_PRIVATE_KEY=@manifestPrivateKey@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    virtualisation.quadlet.containers = {
        ${redisName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = redisName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ redisName ];
                # Pinned: :7-alpine is a moving alias.
                Image = "docker.io/library/redis:7.4-alpine";
                # redis-cli is in the image; the password is in the rendered config.
                HealthCmd = "CMD-SHELL redis-cli --no-auth-warning -a \"$(sed -n 's/^requirepass //p' /etc/redis/redis.conf)\" ping | grep -q PONG";
                HealthInterval = "30s";
                HealthTimeout = "5s";
                HealthRetries = "3";
                HealthStartPeriod = "10s";
                # Bypass docker-entrypoint.sh: as root it re-executes redis as the
                # unprivileged `redis` user, which then cannot read the 0400
                # rendered config or write the 0700 data directory.
                Entrypoint = "redis-server";
                Exec = "/etc/redis/redis.conf";
                Environment = { TZ = cfg.timezone; };
                Volume = [
                    "${config.sops.templates."codeapi-redis.conf".path}:/etc/redis/redis.conf:ro"
                    "${redisVolume}:/data"
                ];
                PodmanArgs = [ "--cpus=1" "--pids-limit=256" ];
                Memory = "512m";
            };
            unitConfig = startLimit;
            serviceConfig.Restart = "always";
        };

        # S3-compatible store for the file server. Not MinIO: its own images are
        # no longer publicly pullable (401 from quay.io, GHCR and Docker Hub).
        # SeaweedFS answers the same S3 client, verified against this exact
        # file-server image before it went in.
        ${s3Name} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = s3Name;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ s3Name ];
                Image = "docker.io/chrislusf/seaweedfs:3.99";
                # Bypass entrypoint.sh: from root it su-execs to the `seaweed`
                # user, which then cannot read the 0400 rendered identity file.
                Entrypoint = "/usr/bin/weed";
                Exec = "server -s3 -s3.port=9000 -s3.config=/etc/seaweedfs/s3.json -dir=/data";
                Environment = { TZ = cfg.timezone; };
                Volume = [
                    "${config.sops.templates."codeapi-s3.json".path}:/etc/seaweedfs/s3.json:ro"
                    "${s3Volume}:/data"
                ];
                PodmanArgs = [ "--cpus=1" "--pids-limit=256" ];
                Memory = "1g";
            };
            unitConfig = startLimit;
            serviceConfig.Restart = "always";
        };

        ${fileServerName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = fileServerName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ fileServerName ];
                Image = image "file-server";
                Environment = {
                    TZ = cfg.timezone;
                    MINIO_BUCKET = s3Bucket;
                    MINIO_ENDPOINT = s3Name;
                    MINIO_PORT = "9000";
                    MINIO_USE_SSL = "false";
                    FILE_SERVER_PORT = "3000";
                    REDIS_HOST = redisName;
                    REDIS_PORT = "6379";
                };
                EnvironmentFile = [ internalEnv ];
                PodmanArgs = [ "--cpus=1" "--pids-limit=512" ];
                Memory = "1g";
            } // (healthCheck 3000 "/health");
            unitConfig = {
                Wants = [ "${redisName}.service" "${s3Name}.service" ];
                After = [ "${redisName}.service" "${s3Name}.service" ];
                # The store answers before its buckets exist; keep retrying, but
                # the shared start limit eventually trips on a permanent fault.
            } // startLimit;
            serviceConfig.Restart = "always";
        };

        ${toolCallName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = toolCallName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ toolCallName ];
                Image = image "tool-call-server";
                Environment = {
                    TZ = cfg.timezone;
                    TOOL_CALL_SERVER_PORT = "3033";
                    TOOL_CALL_REQUEST_TIMEOUT = "300000";
                    TOOL_CALL_SESSION_EXPIRY = "600";
                    REDIS_HOST = redisName;
                    REDIS_PORT = "6379";
                };
                EnvironmentFile = [ internalEnv ];
                PodmanArgs = [ "--cpus=1" "--pids-limit=512" ];
                Memory = "1g";
            } // (healthCheck 3033 "/health");
            unitConfig = {
                Wants = [ "${redisName}.service" ];
                After = [ "${redisName}.service" ];
            } // startLimit;
            serviceConfig.Restart = "always";
        };

        ${gatewayName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = gatewayName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ gatewayName ];
                Image = image "egress-gateway";
                Environment = {
                    TZ = cfg.timezone;
                    SERVICE_NAME = "egress-gateway";
                    CODEAPI_HARDENED_SANDBOX_MODE = "true";
                    CODEAPI_EGRESS_LEDGER_REQUIRED = "true";
                    EGRESS_GATEWAY_PORT = "3190";
                    EGRESS_GATEWAY_FILE_SERVER_URL = "http://${fileServerName}:3000";
                    EGRESS_GATEWAY_TOOL_CALL_SERVER_URL = "http://${toolCallName}:3033";
                    EGRESS_GATEWAY_MAX_TOOL_CALL_BYTES = "1048576";
                    REDIS_HOST = redisName;
                    REDIS_PORT = "6379";
                };
                EnvironmentFile = [
                    internalEnv
                    config.sops.templates."codeapi-gateway.env".path
                ];
                PodmanArgs = [ "--cpus=1" "--pids-limit=512" ];
                Memory = "1g";
            };
            unitConfig = {
                Wants = [ "${fileServerName}.service" "${toolCallName}.service" "${redisName}.service" ];
                After = [ "${fileServerName}.service" "${toolCallName}.service" "${redisName}.service" ];
            } // startLimit;
            serviceConfig.Restart = "always";
        };

        # The sandbox is the only unit that needs a device, and the only one that
        # must stay container-root: libkrun refuses a non-root in-container user.
        # Hardened mode rejects any CODEAPI_*/REDIS_*/MINIO_* variable here, so it
        # deliberately gets no env file.
        ${sandboxName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = sandboxName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ sandboxName ];
                Image = sandboxImage;
                AddDevice = [ "/dev/kvm:/dev/kvm" ];
                Environment = {
                    TZ = cfg.timezone;
                    KVM_ENABLED = "true";
                    CODEAPI_HARDENED_SANDBOX_MODE = "true";
                    SANDBOX_USE_CGROUPV2 = "true";
                    EGRESS_GATEWAY_URL = "http://${gatewayName}:3190";
                    SANDBOX_ALLOWED_LOCAL_NETWORK_PORT = "3190";
                    SANDBOX_FORWARD_TARGET = "${gatewayName}:3190";
                    SANDBOX_REQUIRE_EGRESS_MANIFEST = "true";
                    SANDBOX_PACKAGES_DIRECTORY = "/pkgs";
                    # The KVM path must not hand this directory to libkrun as a
                    # long-lived virtio-fs share.
                    LAUNCHER_PACKAGES_HOST = "/disabled-host-packages";
                    LAUNCHER_VCPUS = "2";
                    LAUNCHER_RAM_MIB = "2048";
                    LAUNCHER_LOG_LEVEL = "3";
                    SANDBOX_LOG_LEVEL = "DEBUG";
                    SANDBOX_OUTPUT_MAX_SIZE = "65536";
                    SANDBOX_EXECUTE_BODY_LIMIT = "50mb";
                    SANDBOX_MAX_CONCURRENT_JOBS = "2";
                    SANDBOX_PER_JOB_UIDS = "true";
                    SANDBOX_JOB_UID_BASE = "200000";
                    SANDBOX_JOB_GID_BASE = "200000";
                    SANDBOX_WORKSPACE_REAPER_MAX_AGE_SECONDS = "3600";
                    SANDBOX_RUN_TIMEOUT = "300000";
                    SANDBOX_RUN_CPU_TIME = "300000";
                    SANDBOX_COMPILE_TIMEOUT = "30000";
                    SANDBOX_RUNNER_CLOCK_SKEW_LIVENESS_LIMIT_SECONDS = "10";
                    SANDBOX_RUNNER_HEALTHCHECK_TIMEOUT_SECONDS = "2";
                };
                EnvironmentFile = [ config.sops.templates."codeapi-sandbox.env".path ];
                Volume = [ "${packageVolume}:/host-packages:ro" ];
                PodmanArgs = [ "--cpus=4" "--pids-limit=1024" ];
                Memory = "6g";
            };
            unitConfig = {
                Wants = [ "${gatewayName}.service" ];
                After = [ "${projectName}-sandbox-build.service" "${gatewayName}.service" ];
            } // startLimit;
            serviceConfig.Restart = "always";
        };

        ${apiName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = apiName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ apiName projectName ];
                Image = image "api";
                Environment = {
                    TZ = cfg.timezone;
                    # Authentication: LibreChat mints, the API verifies.
                    LOCAL_MODE = "false";
                    CODEAPI_AUTH_PROVIDER = "librechat-jwt";
                    CODEAPI_JWT_KID = jwt.kid;
                    CODEAPI_JWT_ISSUER = jwt.issuer;
                    CODEAPI_JWT_AUDIENCE = jwt.audience;
                    CODEAPI_JWT_ALLOWED_ALGS = jwt.algorithm;
                    CODEAPI_JWT_CLOCK_SKEW_SECONDS = "30";
                    CODEAPI_JWT_MAX_TTL_SECONDS = "300";
                    CODEAPI_JWT_KEY_CACHE_TTL_SECONDS = "30";
                    CODEAPI_JWT_SINGLE_TENANT_ID = jwt.tenantId;
                    CODEAPI_HARDENED_SANDBOX_MODE = "true";
                    CODEAPI_BRIDGE_AUTH_MODE = "paired";
                    # Upstream compose default. Without it the API demands
                    # CODEAPI_BRIDGE_WORKER_ID (secure-startup.ts:60-70).
                    CODEAPI_BRIDGE_DYNAMIC_WORKERS = "true";
                    CODEAPI_BRIDGE_MAX_WORKSPACE_LEASE_SLOTS = "1";
                    CODEAPI_HTTP_JSON_LIMIT = "50mb";
                    SERVICE_PORT = "3112";
                    SANDBOX_ENDPOINT = "http://${sandboxName}:2000/api/v2";
                    EGRESS_GATEWAY_URL = "http://${gatewayName}:3190";
                    FILE_SERVER_URL = "http://${fileServerName}:3000";
                    TOOL_CALL_SERVER_URL = "http://${toolCallName}:3033";
                    REDIS_HOST = redisName;
                    REDIS_PORT = "6379";
                };
                EnvironmentFile = [
                    internalEnv
                    config.sops.templates."codeapi-api.env".path
                ];
                PodmanArgs = [ "--cpus=2" "--pids-limit=1024" ];
                Memory = "2g";
            } // (healthCheck 3112 "/v1/health");
            unitConfig = {
                Wants = [
                    "${redisName}.service"
                    "${sandboxName}.service"
                    "${gatewayName}.service"
                    "${fileServerName}.service"
                    "${toolCallName}.service"
                ];
                After = [
                    "${redisName}.service"
                    "${sandboxName}.service"
                    "${gatewayName}.service"
                    "${fileServerName}.service"
                    "${toolCallName}.service"
                ];
            } // startLimit;
            serviceConfig.Restart = "always";
        };

        ${workerName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = workerName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ workerName ];
                Image = image "worker";
                Environment = {
                    TZ = cfg.timezone;
                    LOCAL_MODE = "false";
                    CODEAPI_HARDENED_SANDBOX_MODE = "true";
                    CODEAPI_BRIDGE_AUTH_MODE = "paired";
                    CODEAPI_BRIDGE_DYNAMIC_WORKERS = "true";
                    CODEAPI_BRIDGE_MAX_WORKSPACE_LEASE_SLOTS = "1";
                    CODEAPI_JWT_SINGLE_TENANT_ID = jwt.tenantId;
                    SANDBOX_ENDPOINT = "http://${sandboxName}:2000/api/v2";
                    EGRESS_GATEWAY_URL = "http://${gatewayName}:3190";
                    REDIS_HOST = redisName;
                    REDIS_PORT = "6379";
                    PYTHON_CONCURRENCY = "1";
                    OTHER_CONCURRENCY = "8";
                    WORKER_HEALTH_PORT = "3113";
                };
                EnvironmentFile = [
                    internalEnv
                    config.sops.templates."codeapi-worker.env".path
                ];
                PodmanArgs = [ "--cpus=2" "--pids-limit=1024" ];
                Memory = "2g";
            } // (healthCheck 3113 "/health");
            unitConfig = {
                Wants = [ "${redisName}.service" "${sandboxName}.service" ];
                After = [ "${redisName}.service" "${sandboxName}.service" ];
            } // startLimit;
            serviceConfig.Restart = "always";
        };
    };
}
