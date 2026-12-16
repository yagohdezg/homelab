{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    projectName = "open-webui";

    aiUser = cfg.aiUser;
    aiUid = cfg.aiUid;

    dataDir = "${cfg.paths.data.hot}/${projectName}";

    aiNet = "ai";
    searxngName = "searxng";
    openTerminalName = "open-terminal";

    openTerminalPrompt = lib.concatStringsSep " " [
        "You have access to a Linux computer ({{os}} {{kernel}} {{arch}}, shell {{shell}}, Python {{python_version}})."
        "Use your tools to do the work: run commands, read and write files, verify the current state first, and check command output before continuing."
        "For Excel, PDF, CSV and similar document files, use code in the sandbox under the hood: read them with code instead of relying on extracted text, and when the user asks for such a file, generate the real file with code, never just a table in the chat."
        "Assume the user is NOT technical unless they explicitly ask for technical detail."
        "When you use the terminal or code to complete a task, do NOT show raw scripts, commands, diffs, logs or tool output in the chat; just carry out the task and reply in plain language with the result."
        "Keep any scratch or helper scripts in a temporary directory and delete them when the task is done - do not leave them in the user's home/workspace and do not attach them to the chat."
        "Only show code, commands, file paths or other technical detail when the user explicitly asks for it."
    ];

    dns = "10.64.0.1";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 3010 ];

    users.groups.${cfg.aiGroup} = { };
    users.users.${aiUser} = {
        isNormalUser = true;
        uid = aiUid;
        group = cfg.aiGroup;
        linger = true;
        subUidRanges = [ { startUid = 200000; count = 65536; } ];
        subGidRanges = [ { startGid = 200000; count = 65536; } ];
    };

    sops.secrets."${projectName}/secret_key" = {};
    sops.secrets."${projectName}/admin_password" = {};

    sops.secrets."open-terminal/api_key" = {};
    sops.secrets."searxng/secret_key" = {};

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
                cfg.adminEmail
                config.sops.placeholder."${projectName}/admin_password"
                config.sops.placeholder."open-terminal/api_key"
            ]
            ''
                WEBUI_SECRET_KEY=@webuiSecretKey@
                WEBUI_URL=https://chat.@siteDns@
                WEBUI_ADMIN_EMAIL=@adminEmail@
                WEBUI_ADMIN_PASSWORD=@adminPassword@
                WEBUI_ADMIN_NAME=Admin
                ENABLE_SIGNUP=false
                DEFAULT_USER_ROLE=pending
                ENABLE_DIRECT_CONNECTIONS=false
                ENABLE_OLLAMA_API=false
                WEBUI_SESSION_COOKIE_SECURE=true
                WEBUI_AUTH_COOKIE_SECURE=true
                DATABASE_POOL_SIZE=8
                REDIS_URL=redis://redis:6379/0
                WEBSOCKET_MANAGER=redis

                ENABLE_WEB_SEARCH=true
                WEB_SEARCH_ENGINE=searxng
                SEARXNG_QUERY_URL=http://${searxngName}:8080/search?q=<query>&format=json
                SEARXNG_LANGUAGE=all
                WEB_SEARCH_RESULT_COUNT=5

                DEFAULT_MODEL_METADATA={"capabilities":{"vision":true,"web_search":true,"code_interpreter":true,"file_context":true,"image_generation":true}}

                TERMINAL_SERVER_CONNECTIONS=[{"id":"open-terminal","url":"http://${openTerminalName}:8000","key":"@terminalApiKey@","name":"Open Terminal","auth_type":"bearer","config":{"access_grants":[]}}]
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
        ${aiNet} = { uid = cfg.aiUid; };
        ${openTerminalName} = { uid = cfg.aiUid; };
    };

    virtualisation.quadlet.containers = {
        ${projectName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = projectName;
                Network = [ "${aiNet}.network" "${openTerminalName}.network" ];
                Image = "ghcr.io/open-webui/open-webui:main";
                DNS = dns;
                Environment = { TZ = cfg.timezone; };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                PublishPort = [ "3010:8080" ];
                Volume = [ "${dataDir}:/app/backend/data" ];
            };
            unitConfig = {
                Wants = [ "${aiNet}-redis.service" "${openTerminalName}.service" ];
                After = [ "${aiNet}-redis.service" "${openTerminalName}.service" ];
            };
            serviceConfig.Restart = "always";
        };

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

        ${openTerminalName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = openTerminalName;
                Network = [ "${openTerminalName}.network" ];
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
                Volume = [ "${openTerminalName}-data:/home" ];
            };
            serviceConfig.Restart = "always";
        };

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
