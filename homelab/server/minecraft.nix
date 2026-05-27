{ config, lib, pkgs, ... }:

let
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
    dockerHome = "/etc/images";
    dockerCompose = "${dockerHome}/minecraft-compose.yml";
in {
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 25565 25570);

    environment.etc."images/minecraft-compose.yml" = {
        source = ../images/minecraft-compose.yml;
        mode = "600";
        user = "server";
    };

    systemd.services.minecraft = {
        enable = true;
        description = "minecraft docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name minecraft -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name minecraft -f ${dockerCompose} down";
            Restart = "no";
        };
    };

    # systemd.timers.minecraft-start = {
    #     description = "Start minecraft daily at 9am";
    #     timerConfig = {
    #         OnCalendar = "*-*-* 09:00:00";
    #         Unit = "minecraft.service";
    #     };
    #     wantedBy = [ "timers.target" ];
    # };

    # systemd.services.minecraft-stop = {
    #     description = "Stop minecraft at 10pm";
    #     after = [ "minecraft.service" ];
    #     serviceConfig = {
    #         Type = "oneshot";
    #         ExecStart = "${pkgs.systemd}/bin/systemctl stop minecraft.service";
    #     };
    # };

    # systemd.timers.minecraft-stop = {
    #     description = "Stop minecraft daily at 10pm";
    #     timerConfig = {
    #         OnCalendar = "*-*-* 22:00:00";
    #     };
    #     wantedBy = [ "timers.target" ];
    # };
}
