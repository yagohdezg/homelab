{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    user = cfg.user;
    group = config.users.users.${user}.group;

    # One user-owned root per storage class. Rootless podman creates the
    # per-service subdirectories inside these on demand, so no per-app list
    # needs to be maintained here.
    roots = [ cfg.paths.data.hot cfg.paths.config cfg.paths.cache cfg.paths.logs cfg.paths.containers ];

    # Keep rootless podman's image/overlay store off the root filesystem.
    storageConf = ''
        [storage]
        driver = "overlay"
        graphroot = "${cfg.paths.containers}"
        runroot = "/run/user/${toString cfg.userUid}/containers"
    '';
in {
    systemd.tmpfiles.rules =
        map (root: "d ${root} 0755 ${user} ${group} -") roots
        ++ [
            "d /home/${user}/.config 0755 ${user} ${group} -"
            "d /home/${user}/.config/containers 0755 ${user} ${group} -"
            "L+ /home/${user}/.config/containers/storage.conf - - - - ${pkgs.writeText "storage.conf" storageConf}"
        ];
}
