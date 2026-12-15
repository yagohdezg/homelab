{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    monitorUser = cfg.monitorUser;
    monitorGroup = cfg.monitorGroup;
    monitorUid = cfg.monitorUid;
in {
    users.groups.${monitorGroup} = { };
    users.users.${monitorUser} = {
        isNormalUser = true;
        uid = monitorUid;
        group = monitorGroup;
        extraGroups = [ "systemd-journal" ];
        home = "/home/${monitorUser}";
        homeMode = "0700";
        openssh.authorizedKeys.keys = cfg.openssh.monitorAuthorizedKeys or [ ];
        packages = with pkgs; [
            sysstat
            lm_sensors
            lsof
            pciutils
            iproute2
            procps
            curl
            jq
            ripgrep
            htop
        ];
    };

    services.openssh.extraConfig = lib.mkAfter ''
        Match User ${monitorUser}
            AllowTcpForwarding no
            AllowAgentForwarding no
            X11Forwarding no
            PermitTunnel no
            PermitUserRC no
    '';
}
