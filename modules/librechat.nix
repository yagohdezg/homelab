{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;

    # Shared, internal podman networks of the AI stack: `ai` for the app tier and
    # `litellm` because LibreChat must reach the proxy by container name.
    aiNet = "ai";
    litellmNet = "litellm";

    name = "librechat";
    mongoName = "librechat-mongo";
    adminPanelName = "librechat-admin-panel";

    # Registered in modules/site.nix as libre.${cfg.dns}.
    port = 3013;
    # nginx proxies to ${port}; inside the image the app listens on ${appPort}.
    appPort = 3080;

    # Standalone admin panel (github.com/ClickHouse/librechat-admin-panel),
    # registered in modules/site.nix as admin.libre.${cfg.dns}. It drives the
    # app's /api/admin/* endpoints and shares the MongoDB, so it keeps no
    # database of its own.
    adminPanelPort = 3015;
    adminPanelAppPort = 3000;
in {
    # nginx on the mac-mini is the only client, over the WireGuard hub.
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port adminPanelPort ];

    # LibreChat does not generate these itself; without JWT_SECRET it exits with
    # "JwtStrategy requires a secret or key" and crash-loops. CREDS_KEY is 32
    # bytes (64 hex chars) and CREDS_IV is 16 bytes (32 hex chars).
    sops.secrets."librechat/jwt_secret" = {};
    sops.secrets."librechat/jwt_refresh_secret" = {};
    sops.secrets."librechat/creds_key" = {};
    sops.secrets."librechat/creds_iv" = {};
    # Session encryption key for the admin panel; min 32 characters.
    sops.secrets."librechat/admin_panel_session_secret" = {};
    # OAuth client for the Gmail MCP server, registered in the Google Cloud
    # project; the same app credential is shared by every user.
    sops.secrets."librechat/gmail_mcp_client_id" = {};
    sops.secrets."librechat/gmail_mcp_client_secret" = {};

    sops.templates."librechat.env" = {
        content = builtins.replaceStrings
            [ "@jwtSecret@" "@jwtRefreshSecret@" "@credsKey@" "@credsIv@" "@codeapiJwtPrivateJwk@" "@gmailMcpClientId@" "@gmailMcpClientSecret@" ]
            [
                config.sops.placeholder."librechat/jwt_secret"
                config.sops.placeholder."librechat/jwt_refresh_secret"
                config.sops.placeholder."librechat/creds_key"
                config.sops.placeholder."librechat/creds_iv"
                config.sops.placeholder."codeapi/jwt_private_jwk"
                config.sops.placeholder."librechat/gmail_mcp_client_id"
                config.sops.placeholder."librechat/gmail_mcp_client_secret"
            ]
            ''
                JWT_SECRET=@jwtSecret@
                JWT_REFRESH_SECRET=@jwtRefreshSecret@
                CREDS_KEY=@credsKey@
                CREDS_IV=@credsIv@
                CODEAPI_JWT_PRIVATE_JWK_JSON=@codeapiJwtPrivateJwk@
                GMAIL_MCP_CLIENT_ID=@gmailMcpClientId@
                GMAIL_MCP_CLIENT_SECRET=@gmailMcpClientSecret@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    # The panel refuses to start without SESSION_SECRET.
    sops.templates."librechat-admin-panel.env" = {
        content = builtins.replaceStrings
            [ "@sessionSecret@" ]
            [ config.sops.placeholder."librechat/admin_panel_session_secret" ]
            ''
                SESSION_SECRET=@sessionSecret@
            '';
        mode = "0400";
        owner = cfg.aiUser;
    };

    virtualisation.quadlet.containers = {
        ${name} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = name;
                Network = [ "${aiNet}.network" "${litellmNet}.network" ];
                NetworkAlias = [ name ];
                Image = "ghcr.io/danny-avila/librechat:latest";
                # nginx on the mac-mini reaches the app over the WireGuard hub.
                PublishPort = [ "${toString port}:${toString appPort}" ];
                Environment = {
                    TZ = cfg.timezone;
                    HOST = "0.0.0.0";
                    PORT = "${toString appPort}";
                    APP_TITLE = "example Chat";
                    MONGO_URI = "mongodb://${mongoName}:27017/LibreChat";
                    CONFIG_PATH = "/app/librechat.yaml";
                    DOMAIN_CLIENT = "https://libre.${cfg.dns}";
                    DOMAIN_SERVER = "https://libre.${cfg.dns}";
                    TRUST_PROXY = "1";
                    # No Meilisearch or RAG API container in this stack.
                    NO_INDEX = "true";
                    SEARCH = "false";
                    # Self-registration is closed. New accounts are created by an
                    # admin with `npm run create-user` inside this container; the
                    # admin panel lists/search users but cannot create them.
                    # The first account made while this was open is the admin.
                    ALLOW_REGISTRATION = "false";
                    ALLOW_EMAIL_LOGIN = "true";
                    ALLOW_SOCIAL_LOGIN = "false";
                    ALLOW_PASSWORD_RESET = "false";
                    DEBUG_LOGGING = "false";
                    NODE_MAX_OLD_SPACE_SIZE = "2048";
                    # No trailing slash. When set, admins also get an "Admin
                    # Panel" link under Settings -> General.
                    ADMIN_PANEL_URL = "https://admin.libre.${cfg.dns}";
                    # Code Interpreter, reachable by container name on the "ai"
                    # network. LibreChat mints a per-user EdDSA JWT that the Code
                    # API verifies with the matching public JWKS; the private JWK
                    # rides in the env file below.
                    # The Code API mounts its routes under /v1 (POST /v1/exec).
                    LIBRECHAT_CODE_BASEURL = "http://codeapi:3112/v1";
                    CODEAPI_AUTH_PROVIDER = "librechat-jwt";
                    CODEAPI_JWT_ALGORITHM = cfg.services.codeapi.jwt.algorithm;
                    CODEAPI_JWT_KID = cfg.services.codeapi.jwt.kid;
                    CODEAPI_JWT_ISSUER = cfg.services.codeapi.jwt.issuer;
                    CODEAPI_JWT_AUDIENCE = cfg.services.codeapi.jwt.audience;
                    CODEAPI_JWT_TTL_SECONDS = "300";
                    CODEAPI_JWT_MINT_CACHE_SECONDS = "30";
                    CODEAPI_JWT_SINGLE_TENANT_ID = cfg.services.codeapi.jwt.tenantId;
                };
                EnvironmentFile = [ config.sops.templates."librechat.env".path ];
                Volume = [
                    # Named podman volumes: nothing to create by hand, and a
                    # container recreate keeps sessions and encrypted user keys.
                    "${name}-data:/app/data"
                    "${name}-uploads:/app/uploads"
                    "${name}-images:/app/client/public/images"
                    "${../config/librechat.yaml}:/app/librechat.yaml:ro"
                ];
            };
            unitConfig = {
                Requires = [ "${mongoName}.service" ];
                After = [ "${mongoName}.service" ];
            };
            serviceConfig.Restart = "always";
        };

        ${adminPanelName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = adminPanelName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ adminPanelName ];
                Image = "ghcr.io/clickhouse/librechat-admin-panel:latest";
                PublishPort = [ "${toString adminPanelPort}:${toString adminPanelAppPort}" ];
                Environment = {
                    TZ = cfg.timezone;
                    PORT = "${toString adminPanelAppPort}";
                    # Server-side reach to the app over the "ai" network, not the
                    # published port: the panel must not depend on the wg-hub hop.
                    API_SERVER_URL = "http://${name}:${toString appPort}";
                    # Browser-facing API URL, used for the OAuth/SSO redirect.
                    VITE_API_BASE_URL = "https://libre.${cfg.dns}";
                    SESSION_COOKIE_SECURE = "true";
                };
                EnvironmentFile = [ config.sops.templates."librechat-admin-panel.env".path ];
            };
            unitConfig = {
                Requires = [ "${name}.service" ];
                After = [ "${name}.service" ];
            };
            serviceConfig.Restart = "always";
        };

        ${mongoName} = {
            uid = cfg.aiUid;
            containerConfig = {
                ContainerName = mongoName;
                Network = [ "${aiNet}.network" ];
                NetworkAlias = [ mongoName ];
                Image = "docker.io/library/mongo:8";
                Environment = { TZ = cfg.timezone; };
                # No credentials and no published port: the container is only
                # reachable from the internal podman network.
                Volume = [ "${mongoName}-data:/data/db" ];
            };
            serviceConfig.Restart = "always";
        };
    };
}
