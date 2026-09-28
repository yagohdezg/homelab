{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
in {
    sops.secrets."wireguard/server_private_key" = {};

    # All DNS is forced through Mullvad's DoT resolver, which cannot resolve LAN
    # names, so pin the WireGuard endpoint name locally.
    networking.hosts."${cfg.hosts.mac-mini.ip}" = [ "mac-mini" ];

    networking.wireguard.interfaces.wg-hub = {
        ips = [ "10.100.0.5/32" ];
        privateKeyFile = config.sops.secrets."wireguard/server_private_key".path;
        peers = [{
            publicKey = "REPLACE_WITH_WIREGUARD_PUBLIC_KEY";
            endpoint = "mac-mini:51820";
            allowedIPs = [ "10.100.0.0/24" ];
            persistentKeepalive = 25;
        }];
    };
}
