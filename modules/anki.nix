{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    svc = cfg.services.anki;
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ svc.port ];

    sops.secrets = lib.listToAttrs (map (user:
        lib.nameValuePair "anki/${user}_password" { }
    ) svc.users);

    services.anki-sync-server = {
        enable = true;
        address = "0.0.0.0";
        port = svc.port;
        users = map (user: {
            username = user;
            passwordFile = config.sops.secrets."anki/${user}_password".path;
        }) svc.users;
    };

    systemd.services.anki-sync-server.environment.MAX_SYNC_PAYLOAD_MEGS = toString svc.maxSyncPayloadMegs;
}
