{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;

    aiNet = "ai";
    name = "gmail-mcp";

    appPort = 8787;
    port = 3016;

    image = "localhost/${name}:latest";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    sops.secrets."librechat/gmail_mcp_client_id" = {};
    sops.secrets."librechat/gmail_mcp_client_secret" = {};

    sops.templates."${name}.env" = {
        content = builtins.replaceStrings
            [ "@clientId@" "@clientSecret@" ]
            [
                config.sops.placeholder."librechat/gmail_mcp_client_id"
                config.sops.placeholder."librechat/gmail_mcp_client_secret"
            ]
            ''
                GMAIL_MCP_CLIENT_ID=@clientId@
                GMAIL_MCP_CLIENT_SECRET=@clientSecret@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    virtualisation.quadlet.enable = true;

    virtualisation.quadlet.builds.${name} = {
        uid = cfg.aiUid;
        buildConfig = {
            ImageTag = image;
            File = "${../services/gmail-mcp/Dockerfile}";
            SetWorkingDirectory = "${../services/gmail-mcp}";
        };
        serviceConfig = {
            TimeoutStartSec = 1800;
            Restart = "on-failure";
            RestartSec = 30;
            ExecStartPost = "-${pkgs.systemd}/bin/systemctl --user restart --no-block ${name}.service";
        };
    };

    virtualisation.quadlet.containers.${name} = {
        uid = cfg.aiUid;
        containerConfig = {
            ContainerName = name;
            Network = [ "${aiNet}.network" ];
            NetworkAlias = [ name ];
            Image = image;
            PublishPort = [ "${toString port}:${toString appPort}" ];
            Environment = {
                TZ = cfg.timezone;
                PORT = toString appPort;
                GMAIL_MCP_PUBLIC_URL = "https://gmail.${cfg.dns}";
                GMAIL_MCP_DB = "/data/gmail-mcp.db";
            };
            EnvironmentFile = [ config.sops.templates."${name}.env".path ];
            Volume = [ "${name}-data:/data" ];
            HealthCmd = "CMD-SHELL curl -fsS http://127.0.0.1:${toString appPort}/healthz || exit 1";
            HealthInterval = "30s";
            HealthTimeout = "10s";
            HealthRetries = "3";
            HealthStartPeriod = "20s";
        };
        unitConfig = {
            Requires = [ "${name}-build.service" ];
            After = [ "${name}-build.service" ];
            StartLimitIntervalSec = 0;
        };
        serviceConfig.Restart = "always";
    };
}
