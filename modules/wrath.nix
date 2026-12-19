{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.wrath;
    svc = cfg.services.wrath;
    projectName = "wrath";

    port = svc.port;
    dataDir = "${cfg.paths.data.hot}/${projectName}";

    wrathConfig = pkgs.writeText "wrath.toml" ''
        [daemon]
        bus_id = "home"
        bind_addr = "0.0.0.0:8787"
        data_dir = "/var/lib/wrath"
        state_db = "/var/lib/wrath/state.db"
        log_level = "info"
        time_zone = "${cfg.timezone}"

        [vault]
        enabled = true
        path = "/var/lib/wrath/vault.bin"

        [recorder]
        enabled = true

        [clock]
        enabled = true

        [[clock.schedules]]
        name = "minute"
        interval_ms = 60000

        [flows]
        enabled = true

        [discovery]
        enabled = false
    '';
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ port ];

    systemd.tmpfiles.rules = [
        "d ${dataDir} 0700 ${stack.user} ${stack.user} -"
    ];

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks.${projectName} = { uid = stack.uid; };

    virtualisation.quadlet.containers.${projectName} = {
        uid = stack.uid;
        containerConfig = {
            ContainerName = projectName;
            Network = [ "${projectName}.network" ];
            Image = svc.image;
            UserNS = "keep-id:uid=10001,gid=10001";
            PublishPort = [ "${toString port}:8787" ];
            Environment = { TZ = cfg.timezone; };
            Volume = [
                "${dataDir}:/var/lib/wrath"
                "${wrathConfig}:/etc/wrath/wrath.toml:ro"
            ];
        };
        serviceConfig.Restart = "always";
    };
}
