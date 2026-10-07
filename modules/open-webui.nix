{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    projectName = "open-webui";

    # Own the entire AI stack as a dedicated unprivileged user. Rootless podman
    # maps container root to the host user that runs podman, so without this a
    # container escape would land as `server` and reach every other service's
    # files. `ai` has a private group (not `users`) and its own subuid range.
    aiUser = cfg.aiUser;
    aiUid = cfg.aiUid;

    dataDir = "${cfg.paths.data.hot}/${projectName}";

    litellmName = "litellm";
    litellmDir = "${cfg.paths.data.hot}/litellm";
    litellmDbDir = "${litellmDir}/db";

    # Shared internal network: Open WebUI reaches SearXNG (web search) and
    # Open Terminal (code/execution sandbox) by DNS alias. Nothing published.
    aiNet = "ai";
    searxngName = "searxng";
    openTerminalName = "open-terminal";

    # System prompt for the Open Terminal agent (Open WebUI fetches it from the
    # terminal server and uses it for terminal chats). Setting it REPLACES Open
    # Terminal's default prompt, so the tool-usage guidance is included here.
    # {{os}}/{{shell}}/{{python_version}} etc. are expanded by Open Terminal.
    openTerminalPrompt = lib.concatStringsSep " " [
        "You have access to a Linux computer ({{os}} {{kernel}} {{arch}}, shell {{shell}}, Python {{python_version}})."
        "Use your tools to do the work: run commands, read and write files, verify the current state first, and check command output before continuing."
        "For Excel, PDF, CSV and similar document files, use code in the sandbox under the hood: read them with code instead of relying on extracted text, and when the user asks for such a file, generate the real file with code, never just a table in the chat."
        "Assume the user is NOT technical unless they explicitly ask for technical detail."
        "When you use the terminal or code to complete a task, do NOT show raw scripts, commands, diffs, logs or tool output in the chat; just carry out the task and reply in plain language with the result."
        "Keep any scratch or helper scripts in a temporary directory and delete them when the task is done - do not leave them in the user's home/workspace and do not attach them to the chat."
        "Only show code, commands, file paths or other technical detail when the user explicitly asks for it."
    ];

    # Host resolv.conf points at systemd-resolved's 127.0.0.53, which is not
    # reachable from inside the container netns. Use Mullvad's in-tunnel
    # resolver (same as immich) so OpenRouter hostnames resolve.
    dns = "10.64.0.1";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 3010 3011 ];

    # Dedicated user/group for the AI stack. Private primary group so it is NOT
    # in `users` and cannot read group-owned files of other services.
    users.groups.${cfg.aiGroup} = { };
    users.users.${aiUser} = {
        isNormalUser = true;
        uid = aiUid;
        group = cfg.aiGroup;
        linger = true;
        # Explicit, non-overlapping range (server already owns 100000-165535;
        # autoSubUidGidRange would hand out the same 100000 range).
        subUidRanges = [ { startUid = 200000; count = 65536; } ];
        subGidRanges = [ { startGid = 200000; count = 65536; } ];
    };

    # No systemd-tmpfiles here: the AI data dirs are created by hand (owned by
    # `ai`). See the deploy notes; tmpfiles also refuses cross-owner parent
    # transitions like /var/lib/podman/data (server) -> .../litellm (ai).

    sops.secrets."${projectName}/secret_key" = {};
    sops.secrets."${projectName}/admin_password" = {};

    sops.secrets."litellm/master_key" = {};
    sops.secrets."litellm/salt_key" = {};
    sops.secrets."litellm/postgres_password" = {};
    sops.secrets."open-terminal/api_key" = {};
    sops.secrets."searxng/secret_key" = {};

    # SearXNG internal JSON search API (web search backend). No API key needed;
    # the image auto-generates server.secret_key (no browser sessions to keep).
    environment.etc."searxng/settings.yml".text = ''
        use_default_settings: true
        server:
          bind_address: "0.0.0.0"
          limiter: false
          image_proxy: false
        search:
          formats:
            - html
            - json
    '';

    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [
                "@siteDns@"
                "@webuiSecretKey@"
                "@adminEmail@"
                "@adminPassword@"
                "@terminalApiKey@"
            ]
            [
                cfg.dns
                config.sops.placeholder."${projectName}/secret_key"
                cfg.services.openWebui.adminEmail
                config.sops.placeholder."${projectName}/admin_password"
                config.sops.placeholder."open-terminal/api_key"
            ]
            ''
                WEBUI_SECRET_KEY=@webuiSecretKey@
                WEBUI_URL=https://chat.@siteDns@
                # Creates the first admin on a fresh DB and auto-disables signup.
                WEBUI_ADMIN_EMAIL=@adminEmail@
                WEBUI_ADMIN_PASSWORD=@adminPassword@
                WEBUI_ADMIN_NAME=Admin
                ENABLE_SIGNUP=false
                DEFAULT_USER_ROLE=pending
                # Let each user add their own OpenAI-compatible connection
                # (LiteLLM) with their own key: Settings > Connections.
                ENABLE_DIRECT_CONNECTIONS=true
                # No local Ollama on this host; avoid a dead connection.
                ENABLE_OLLAMA_API=false
                # Served over TLS by nginx.
                WEBUI_SESSION_COOKIE_SECURE=true
                WEBUI_AUTH_COOKIE_SECURE=true
                # SQLite: keep the per-connection page cache from adding up.
                DATABASE_POOL_SIZE=8
                # Redis (ai-redis): shared websocket/session state + caching.
                # These are read at startup from the env, not ConfigVars.
                REDIS_URL=redis://redis:6379/0
                WEBSOCKET_MANAGER=redis

                # Web search via the internal SearXNG container (network "ai").
                # NOTE: ConfigVars are persisted in the DB on first launch, so on
                # an existing instance these are ignored - set them in
                # Admin Settings > Web Search instead.
                ENABLE_WEB_SEARCH=true
                WEB_SEARCH_ENGINE=searxng
                SEARXNG_QUERY_URL=http://${searxngName}:8080/search?q=<query>&format=json
                SEARXNG_LANGUAGE=all
                WEB_SEARCH_RESULT_COUNT=5

                # Default model capabilities (vision/web/code/file upload).
                DEFAULT_MODEL_METADATA={"capabilities":{"vision":true,"web_search":true,"code_interpreter":true,"file_context":true,"image_generation":true}}

                # Open Terminal, admin-configured (proxied through the backend,
                # so its URL/key never reach the browser). Empty access_grants =
                # admin-only; grant trusted users/groups in
                # Admin Settings > Integrations > Open Terminal.
                TERMINAL_SERVER_CONNECTIONS=[{"id":"open-terminal","url":"http://${openTerminalName}:8000","key":"@terminalApiKey@","name":"Open Terminal","auth_type":"bearer","config":{"access_grants":[]}}]
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    sops.templates."litellm-db.env" = {
        content = builtins.replaceStrings
            [ "@postgresPassword@" ]
            [ config.sops.placeholder."litellm/postgres_password" ]
            ''
                POSTGRES_PASSWORD=@postgresPassword@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    sops.templates."litellm.env" = {
        content = builtins.replaceStrings
            [
                "@masterKey@"
                "@saltKey@"
                "@siteDns@"
                # No trailing @: the literal @ before the host below is the
                # userinfo separator and must survive placeholder substitution.
                "@dbPassword"
            ]
            [
                config.sops.placeholder."litellm/master_key"
                config.sops.placeholder."litellm/salt_key"
                cfg.dns
                config.sops.placeholder."litellm/postgres_password"
            ]
            ''
                LITELLM_MASTER_KEY=@masterKey@
                LITELLM_SALT_KEY=@saltKey@
                DATABASE_URL=postgresql://litellm:@dbPassword@db:5432/litellm
                # Manage providers/models from the Admin UI instead of a config file.
                STORE_MODEL_IN_DB=True
                # Direct Connections call this from the browser on chat.<dns>.
                # LibreChat talks to LiteLLM server-to-server, so it needs no
                # CORS origin here.
                LITELLM_CORS_ORIGINS=https://chat.@siteDns@
                PROXY_BASE_URL=https://llm.@siteDns@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    sops.templates."open-terminal.env" = {
        content = builtins.replaceStrings
            [ "@apiKey@" ]
            [ config.sops.placeholder."open-terminal/api_key" ]
            ''
                OPEN_TERMINAL_API_KEY=@apiKey@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    # SearXNG refuses to start with its built-in default secret_key, so set one.
    sops.templates."searxng.env" = {
        content = builtins.replaceStrings
            [ "@secretKey@" ]
            [ config.sops.placeholder."searxng/secret_key" ]
            ''
                SEARXNG_SECRET=@secretKey@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    virtualisation.quadlet.networks = {
        ${litellmName} = { uid = cfg.aiUid; };
        ${aiNet} = { uid = cfg.aiUid; };
    };

    virtualisation.quadlet.containers = {
        ${projectName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = projectName;
                Network = [ "${aiNet}.network" ];
                Image = "ghcr.io/open-webui/open-webui:main";
                DNS = dns;
                Environment = { TZ = cfg.timezone; };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                PublishPort = [ "3010:8080" ];
                Volume = [ "${dataDir}:/app/backend/data" ];
            };
            unitConfig = {
                Wants = [ "${aiNet}-redis.service" ];
                After = [ "${aiNet}-redis.service" ];
            };
            serviceConfig.Restart = "always";
        };

        "${litellmName}-db" = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = "${litellmName}-db";
                Network = [ "${litellmName}.network" ];
                NetworkAlias = [ "db" ];
                Image = "docker.io/library/postgres:16";
                Environment = {
                    POSTGRES_USER = litellmName;
                    POSTGRES_DB = litellmName;
                };
                EnvironmentFile = [ config.sops.templates."litellm-db.env".path ];
                Volume = [ "${litellmDbDir}:/var/lib/postgresql/data" ];
            };
            serviceConfig.Restart = "always";
        };

        ${litellmName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = litellmName;
                Network = [ "${litellmName}.network" ];
                Image = "ghcr.io/berriai/litellm:main-stable";
                DNS = dns;
                Environment = { TZ = cfg.timezone; };
                EnvironmentFile = [ config.sops.templates."litellm.env".path ];
                PublishPort = [ "3011:4000" ];
            };
            unitConfig = {
                Requires = [ "${litellmName}-db.service" ];
                After = [ "${litellmName}-db.service" ];
            };
            serviceConfig.Restart = "always";
        };

        # Internal JSON search API for Open WebUI's web search.
        ${searxngName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = searxngName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ searxngName ];
                Image = "docker.io/searxng/searxng:latest";
                DNS = dns;
                Environment = { TZ = cfg.timezone; };
                EnvironmentFile = [ config.sops.templates."searxng.env".path ];
                Volume = [ "/etc/searxng/settings.yml:/etc/searxng/settings.yml:ro" ];
            };
            serviceConfig.Restart = "always";
        };

        # Code/execution sandbox (real shell, Python, LibreOffice for PDF/Excel,
        # pip installs). Hardened: capped CPU/RAM/PIDs so a runaway command can't
        # starve the host. NOTE: Open Terminal's built-in egress allowlist needs
        # ipset/init-userns privileges and does NOT work under rootless podman, so
        # LAN egress is not blocked here (handle at the host firewall if needed).
        # Multi-user mode is not a boundary between users; grant only trusted
        # users in Admin Settings > Integrations > Open Terminal.
        ${openTerminalName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = openTerminalName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ openTerminalName ];
                Image = "ghcr.io/open-webui/open-terminal:latest";
                DNS = dns;
                Memory = "4g";
                PodmanArgs = [ "--cpus=2" "--pids-limit=512" ];
                Environment = {
                    TZ = cfg.timezone;
                    OPEN_TERMINAL_MULTI_USER = "true";
                    OPEN_TERMINAL_SYSTEM_PROMPT = openTerminalPrompt;
                };
                EnvironmentFile = [ config.sops.templates."open-terminal.env".path ];
                # Named podman volume: no host directory to create by hand.
                Volume = [ "${openTerminalName}-data:/home" ];
            };
            serviceConfig.Restart = "always";
        };

        # Redis for Open WebUI: shared websocket/session state + caching, so a
        # worker/container restart doesn't orphan every client's socket.
        "${aiNet}-redis" = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = "${aiNet}-redis";
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ "redis" ];
                Image = "docker.io/library/redis:7-alpine";
                Environment = { TZ = cfg.timezone; };
            };
            serviceConfig.Restart = "always";
        };
    };
}