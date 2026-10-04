{ config, lib, pkgs, ... }:

{
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 25565 25570);

    virtualisation.quadlet.containers.minecraft = {
        # non-null uid => rootless user unit (no Home Manager needed)
        uid = config.homelab.userUid;

        containerConfig = {
            ContainerName = "minecraft";
            Image = "itzg/minecraft-server";
            Environment = {
                EULA = "TRUE";
                TYPE = "NEOFORGE";
                VERSION = "1.21.1";
                NEOFORGE_VERSION = "21.1.227";
                INIT_MEMORY = config.homelab.services.minecraft.initMemory;
                MAX_MEMORY = config.homelab.services.minecraft.maxMemory;
            };
            PublishPort = [ "25565:25565" ];
            Volume = [ "${config.homelab.paths.data.hot}/minecraft:/data:U" ];
            PodmanArgs = [ "--interactive" "--tty" ];
        };

        serviceConfig.Restart = "on-failure";
    };
}
