{ config, lib, pkgs, ... }:

let 
    NIXOS_VERSION = "24.11";
in {
    imports = [
        ./hardware-configuration.nix
        ./mullvad.nix
        ./drives.nix
        ./nextcloud.nix
        ./minecraft.nix
        ./media_server.nix
        ./ups.nix
        ./observability/observability.nix
        ./home-assistant.nix
    ];

    # Use the systemd-boot EFI boot loader.
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    console.keyMap = "es";
    time.timeZone = "Europe/Madrid";

    networking.firewall.trustedInterfaces = [ "podman0" ];

    # Services
    programs.nix-ld.enable = true;
    services.openssh.enable = true;
    networking.firewall.enable = true;
    virtualisation.containers.enable = true;
    virtualisation.podman = {
        enable = true;
        defaultNetwork.settings.dns_enabled = true;
    };
    systemd.user.sockets.podman.enable = true;

    # System configuration
    system.stateVersion = "${NIXOS_VERSION}";

    nix.settings.trusted-users = [ "server" ];

    environment.systemPackages = with pkgs; [
        jq
        vim
        git
        wget
        tree
        htop
        unzip
        rclone
        restic
        yt-dlp
        ffmpeg-full
        speedtest-cli

        podman
        podman-compose
    ];

    # Group configuration
    users.groups.containers = { };

    # User configuration
    users.users.server.linger = true;
    users.users.server = {
        uid = 1000;
        isNormalUser = true;
        extraGroups = [ "wheel" "podman" "video" "render" "containers" ];
        hashedPassword = "REDACTED_PASSWORD_HASH";
        openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAA... user@host"
        ];
    };

    security.sudo.extraRules = [{
        users = [ "server" ];
        commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }];

    # Graphics configuration
    nixpkgs.config.packageOverrides = pkgs: {
        intel-vaapi-driver = pkgs.intel-vaapi-driver.override { enableHybridCodec = true; };
    };
    hardware.graphics = { # hardware.graphics since NixOS 24.11
        enable = true;
        extraPackages = with pkgs; [
            intel-media-driver # LIBVA_DRIVER_NAME=iHD
            intel-compute-runtime
            vpl-gpu-rt
        ];
    };
    environment.sessionVariables = { LIBVA_DRIVER_NAME = "iHD"; }; # Force intel-media-driver

}