{ config, lib, pkgs, ... }:

# Per-user Gmail MCP server (see services/gmail-mcp). The server is its own
# OAuth 2.1 resource + authorization server: LibreChat detects the 401
# challenge, dynamically registers, and opens a Google sign-in in the browser,
# so the MCP "Connect" button runs the flow natively. It keeps each user's
# Google refresh token, keyed by the OAuth token it issued to that user. The
# OAuth client id/secret are the same Google app credential stored for
# LibreChat; only the Google callback (PUBLIC_URL/oauth/callback) must be
# registered in the Google Cloud OAuth client.
let
    cfg = config.homelab;

    # Shared internal AI network; LibreChat reaches this by container name.
    aiNet = "ai";
    name = "gmail-mcp";

    # Port inside the image.
    appPort = 8787;
    # nginx on the mac-mini proxies gmail.${cfg.dns} here over the WireGuard hub.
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
            # pip install needs the network; retry instead of staying failed.
            TimeoutStartSec = 1800;
            Restart = "on-failure";
            RestartSec = 30;
            # The image tag never changes, so a rebuild alone leaves the old
            # container running; restart it once the new image is built.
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
                # Public base URL; the OAuth redirect the user's browser follows.
                GMAIL_MCP_PUBLIC_URL = "https://gmail.${cfg.dns}";
                GMAIL_MCP_DB = "/data/gmail-mcp.db";
            };
            EnvironmentFile = [ config.sops.templates."${name}.env".path ];
            # Named volume holds per-user refresh tokens.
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
            # The image only exists once the build finishes.
            StartLimitIntervalSec = 0;
        };
        serviceConfig.Restart = "always";
    };
}
