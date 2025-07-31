{ config, lib, pkgs, ... }:

let 
    NIXOS_VERSION = "24.11";
in {
    imports = [
        ./hardware-configuration.nix
        ((builtins.fetchTarball "https://github.com/nix-community/home-manager/archive/release-${NIXOS_VERSION}.tar.gz") + "/nixos")
        ./mullvad.nix
        ./drives.nix
        ./nextcloud.nix
        ./minecraft.nix
        ./media_server.nix
        ./ups.nix
        ./observability.nix
    ];

    # Use the systemd-boot EFI boot loader.
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    console.keyMap = "es";
    time.timeZone = "Europe/Madrid";

    # Services
    services.openssh.enable = true;
    networking.firewall.enable = true;
    virtualisation.docker.enable = true;
    virtualisation.containers.enable = true;

    environment.etc."scripts/docker-prepare.sh" = {
        source = ../scripts/docker-prepare.sh;
        mode = "100";
    };

    systemd.services.docker-prepare = {
        description = "Prepare Docker environment";
        wantedBy = [ "multi-user.target" "docker.service" ];
        serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.bash}/bin/bash /etc/scripts/docker-prepare.sh";
        };
    };

    # System configuration
    system.stateVersion = "${NIXOS_VERSION}";

    environment.systemPackages = with pkgs; [
        vim
        git
        wget
        tree
        htop
        unzip
        yt-dlp
        speedtest-cli

        docker
        docker-compose
    ];

    # User configuration
    users.users.server.linger = true;
    users.users.server = {
        uid = 1000;
        isNormalUser = true;
        extraGroups = [ "wheel" "docker" ];
        hashedPassword = "REDACTED_PASSWORD_HASH";
        openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAA... user@host"
        ];
    };

    home-manager.users.server.home.stateVersion = "${NIXOS_VERSION}";

    # Graphics configuration
    nixpkgs.config.packageOverrides = pkgs: {
        intel-vaapi-driver = pkgs.intel-vaapi-driver.override { enableHybridCodec = true; };
    };
    hardware.graphics = { # hardware.graphics since NixOS 24.11
        enable = true;
        extraPackages = with pkgs; [
            intel-media-driver # LIBVA_DRIVER_NAME=iHD
            intel-vaapi-driver # LIBVA_DRIVER_NAME=i965 (older but works better for Firefox/Chromium)
            libvdpau-va-gl
        ];
    };
    environment.sessionVariables = { LIBVA_DRIVER_NAME = "iHD"; }; # Force intel-media-driver

}