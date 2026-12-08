{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    svc = cfg.services.opencloud;
    name = "opencloud-mcp";

    mcp = pkgs.stdenvNoCC.mkDerivation {
        pname = name;
        version = svc.mcp.version;
        src = pkgs.fetchurl {
            url = "https://github.com/opencloud-eu/opencloud-mcp/releases/download/v${svc.mcp.version}/opencloud-mcp-v${svc.mcp.version}-linux-amd64";
            sha256 = svc.mcp.sha256;
        };
        dontUnpack = true;
        installPhase = ''
            install -Dm755 $src $out/bin/opencloud-mcp
        '';
    };
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ svc.mcp.port ];

    systemd.services.${name} = {
        description = "OpenCloud MCP server (sign-in per request with app tokens)";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        environment = {
            OPENCLOUD_URL = "https://cloud.${cfg.dns}";
            OPENCLOUD_MCP_LISTEN = "0.0.0.0:${toString svc.mcp.port}";
        };
        serviceConfig = {
            ExecStart = "${mcp}/bin/opencloud-mcp";
            DynamicUser = true;
            Restart = "on-failure";
            RestartSec = 10;
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictAddressFamilies = [ "AF_INET" "AF_INET6" ];
            RestrictNamespaces = true;
            LockPersonality = true;
            MemoryDenyWriteExecute = true;
            CapabilityBoundingSet = "";
            SystemCallFilter = [ "@system-service" ];
        };
    };
}
