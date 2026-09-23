{ config, lib, pkgs, ... }:

{
    system.stateVersion = "24.11";

    # Use the systemd-boot EFI boot loader.
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    console.keyMap = "es";
    time.timeZone = config.homelab.timezone;

    networking.firewall.trustedInterfaces = [ "podman0" ];
    networking.firewall.allowedTCPPorts = [ 22 ];

    # Services
    programs.nix-ld.enable = true;
    networking.firewall.enable = true;
    virtualisation.containers.enable = true;
    virtualisation.quadlet.enable = true;
    virtualisation.podman = {
        enable = true;
        defaultNetwork.settings.dns_enabled = true;
    };
    systemd.user.sockets.podman.enable = true;

    # Networking & Security
    services.openssh = {
        enable = true;
        settings = {
            PasswordAuthentication = false;
            PermitRootLogin = "prohibit-password";
            KbdInteractiveAuthentication = false;
            MaxAuthTries = 3;
        };
    };
    services.fail2ban = {
        enable = true;
        bantime = "24h";
        maxretry = 3;
    };

    nix = {
        gc = {
            automatic = true;
            dates = "weekly";
            options = "--delete-older-than 14d";
        };
        settings = {
            auto-optimise-store = true;
            trusted-users = [ "server" ];
            experimental-features = [ "nix-command" "flakes" ];
        };
    };

    environment.systemPackages = with pkgs; [
        jq vim git wget tree htop tmux unzip ffmpeg-full
        podman podman-compose
        rclone restic
        yt-dlp speedtest-cli
    ];

    # Group configuration
    users.groups.containers = { };

    # User configuration
    sops.secrets."passwords/server" = {};
    users.users.server.linger = true;
    users.users.server = {
        isNormalUser = true;
        uid = config.homelab.userUid;
        autoSubUidGidRange = true;
        extraGroups = [ "wheel" "podman" "video" "render" "containers" ];
        hashedPasswordFile = config.sops.secrets."passwords/server".path;
        openssh.authorizedKeys.keys = config.homelab.openssh.authorizedKeys;
    };

    security.sudo.extraRules = [{
        users = [ "server" ];
        commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }];

    # Graphics configuration
    # Kernel 6.18 ships the new "xe" driver which claims Alder Lake (PCI 4680)
    # via modalias at boot but refuses to drive it, preventing i915 from
    # loading and leaving /dev/dri without renderD128 (hardware transcoding).
    boot.blacklistedKernelModules = [ "xe" ];
    boot.kernelModules = [ "i915" ];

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