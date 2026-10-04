{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    user = cfg.user;
    group = config.users.users.${user}.group;

    # One user-owned root per storage class.
    roots = [ cfg.paths.data.hot cfg.paths.config cfg.paths.cache cfg.paths.logs ];

    # Two users cannot share a graphroot: one store and storage.conf per user.
    storageConf = u: ''
        [storage]
        driver = "overlay"
        graphroot = "${cfg.paths.containers}/${u.user}"
        runroot = "/run/user/${toString u.uid}/containers"
    '';

    stacks = lib.attrValues cfg.stacks;
in {
    systemd.tmpfiles.rules =
        map (root: "d ${root} 0755 ${user} ${group} -") roots
        ++ [
            "d ${cfg.paths.containers} 0755 ${user} ${group} -"
            # `server` keeps a rootless podman for manual debugging.
            "d /home/${user}/.config 0755 ${user} ${group} -"
            "d /home/${user}/.config/containers 0755 ${user} ${group} -"
            "L+ /home/${user}/.config/containers/storage.conf - - - - ${pkgs.writeText "storage.conf" ''
                [storage]
                driver = "overlay"
                graphroot = "${cfg.paths.containers}"
                runroot = "/run/user/${toString cfg.userUid}/containers"
            ''}"
        ]
        ++ lib.concatMap (u: [
            "d /var/lib/${u.user} 0700 ${u.user} ${u.user} -"
            "d /var/lib/${u.user}/.config 0755 ${u.user} ${u.user} -"
            "d /var/lib/${u.user}/.config/containers 0755 ${u.user} ${u.user} -"
            "d ${cfg.paths.containers}/${u.user} 0755 ${u.user} ${u.user} -"
            "L+ /var/lib/${u.user}/.config/containers/storage.conf - - - - ${pkgs.writeText "storage-${u.user}.conf" (storageConf u)}"
        ]) stacks;
}
