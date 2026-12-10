{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    user = cfg.user;
    group = config.users.users.${user}.group;
    stacks = lib.attrValues cfg.stacks;

    homeOf = name: config.users.users.${name}.home;
    uidOf = name: config.users.users.${name}.uid;

    roots = [ cfg.paths.data.hot cfg.paths.config cfg.paths.cache cfg.paths.logs ];

    storageConf = name: pkgs.writeText "storage-${name}.conf" ''
        [storage]
        driver = "overlay"
        graphroot = "${homeOf name}/containers"
        runroot = "/run/user/${toString (uidOf name)}/containers"
    '';

    podmanPaths = name: owner: ownerGroup: [
        "d ${homeOf name}/.config 0755 ${owner} ${ownerGroup} -"
        "d ${homeOf name}/.config/containers 0755 ${owner} ${ownerGroup} -"
        "d ${homeOf name}/containers 0700 ${owner} ${ownerGroup} -"
        "L+ ${homeOf name}/.config/containers/storage.conf - - - - ${storageConf name}"
    ];

    containerUsers = [ cfg.aiUid ] ++ map (u: u.uid) stacks;
    pruneTargets = [
        { user = cfg.user; uid = cfg.userUid; }
        { user = cfg.aiUser; uid = cfg.aiUid; }
    ] ++ map (u: { inherit (u) user uid; }) stacks;

    waitForAddress = pkgs.writeShellScript "wait-for-global-address" ''
        ${pkgs.coreutils}/bin/timeout 120 ${pkgs.bash}/bin/bash -c '
            until ${pkgs.iproute2}/bin/ip -4 addr show scope global | ${pkgs.gnugrep}/bin/grep -q "inet "; do
                ${pkgs.coreutils}/bin/sleep 1
            done
        ' || true
    '';
in {
    systemd.services =
        (lib.genAttrs
            (map (uid: "user@${toString uid}") containerUsers)
            (_: {
                overrideStrategy = "asDropin";
                wants = [ "dhcpcd.service" ];
                after = [ "dhcpcd.service" ];
                serviceConfig.ExecStartPre = [ waitForAddress ];
            }))
        // {
            podman-image-prune = {
                description = "Prune unused rootless Podman images across all service users";
                serviceConfig = {
                    Type = "oneshot";
                    WorkingDirectory = "/tmp";
                };
                script = lib.concatMapStringsSep "\n" (u: ''
                    echo "Pruning images for ${u.user}..."
                    ${pkgs.util-linux}/bin/runuser -u ${u.user} -- \
                        ${pkgs.coreutils}/bin/env HOME=${homeOf u.user} XDG_RUNTIME_DIR=/run/user/${toString u.uid} \
                        ${config.virtualisation.podman.package}/bin/podman image prune -af --filter "until=168h" \
                        || echo "prune failed for ${u.user}" >&2
                '') pruneTargets;
            };
        };

    systemd.timers.podman-image-prune = {
        description = "Weekly rootless Podman image prune";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "Sun *-*-* 06:00:00";
            Persistent = true;
        };
    };

    systemd.tmpfiles.rules =
        map (root: "d ${root} 0751 ${user} ${group} -") roots
        ++ [
            "d /var/lib/podman 0751 ${user} ${group} -"
        ]
        ++ podmanPaths user user group
        ++ lib.concatMap (u:
            [ "d ${homeOf u.user} 0700 ${u.user} ${u.user} -" ]
            ++ podmanPaths u.user u.user u.user
        ) stacks;
}
