{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    user = cfg.user;
    group = config.users.users.${user}.group;
    stacks = lib.attrValues cfg.stacks;

    homeOf = name: config.users.users.${name}.home;
    uidOf = name: config.users.users.${name}.uid;

    # One user-owned root per storage class. 0751 keeps the traverse bit that the
    # service users need to reach their own subdirectories, while nobody but the
    # owner can enumerate the domain names.
    roots = [ cfg.paths.data.hot cfg.paths.config cfg.paths.cache cfg.paths.logs ];

    # Two users cannot share a graphroot, so each keeps its store inside its own
    # home (podman's default rootless layout) instead of under a shared root.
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

    # Rootless podman builds the user's network namespace with pasta when that
    # user's first container starts, and pasta copies the host's addresses at
    # that moment. On 2026-10-04 the container users started at 13:11:14 while
    # dhcpcd only completed at 13:11:22, so pasta captured a host with no
    # address and every container of those users got unreachable pasta
    # addresses: container DNS (169.254.1.1) and host.containers.internal
    # (169.254.1.2). That broke Prowlarr's indexers and Open WebUI's LiteLLM
    # connection until the containers were recreated. Hold the container users
    # back until the host has a global address, bounded so a dead network cannot
    # stall the boot forever.
    waitForAddress = pkgs.writeShellScript "wait-for-global-address" ''
        ${pkgs.coreutils}/bin/timeout 120 ${pkgs.bash}/bin/bash -c '
            until ${pkgs.iproute2}/bin/ip -4 addr show scope global | ${pkgs.gnugrep}/bin/grep -q "inet "; do
                ${pkgs.coreutils}/bin/sleep 1
            done
        ' || true
    '';
in {
    systemd.services = lib.genAttrs
        (map (uid: "user@${toString uid}") containerUsers)
        (_: {
            overrideStrategy = "asDropin";
            wants = [ "dhcpcd.service" ];
            after = [ "dhcpcd.service" ];
            serviceConfig.ExecStartPre = [ waitForAddress ];
        });

    systemd.tmpfiles.rules =
        map (root: "d ${root} 0751 ${user} ${group} -") roots
        ++ [
            "d /var/lib/podman 0751 ${user} ${group} -"
        ]
        # `server` keeps a rootless podman for manual debugging. Its home already
        # exists, so only the podman paths are declared for it.
        ++ podmanPaths user user group
        ++ lib.concatMap (u:
            [ "d ${homeOf u.user} 0700 ${u.user} ${u.user} -" ]
            ++ podmanPaths u.user u.user u.user
        ) stacks;
}
