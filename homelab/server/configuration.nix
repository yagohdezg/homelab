{ config, lib, pkgs, ... }:

{
    system.stateVersion = "24.11";

    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    console.keyMap = "es";
    time.timeZone = config.homelab.timezone;

    networking.firewall.trustedInterfaces = [ "podman0" ];
    networking.firewall.allowedTCPPorts = [ 22 ];

    programs.nix-ld.enable = true;
    networking.firewall.enable = true;
    virtualisation.containers.enable = true;
    virtualisation.quadlet.enable = true;
    virtualisation.podman = {
        enable = true;
        defaultNetwork.settings.dns_enabled = true;
    };
    systemd.user.sockets.podman.enable = true;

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
            # `server` is an interactive admin, not a container user.
            trusted-users = [ "root" ];
            experimental-features = [ "nix-command" "flakes" ];
        };
    };

    environment.systemPackages = with pkgs; [
        jq duckdb vim git wget tree htop tmux unzip ffmpeg-full
        podman podman-compose
        rclone restic
        yt-dlp speedtest-cli
    ];

    sops.secrets."passwords/server" = {
        neededForUsers = true;
    };
    users.users.server.linger = true;
    users.users.server = {
        isNormalUser = true;
        uid = config.homelab.userUid;
        autoSubUidGidRange = true;
        # Containers run as the service users; no root-equivalent groups.
        extraGroups = [ "wheel" ];
        hashedPasswordFile = config.sops.secrets."passwords/server".path;
        openssh.authorizedKeys.keys = config.homelab.openssh.authorizedKeys;
    };

    # Passwordless sudo is scoped to the quadlet service users so tooling can
    # reach their rootless podman sockets. Root-level sudo still prompts: the
    # age identity and every sops secret sit behind it, and deploys pass
    # --elevate=sudo --ask-elevate-password for that reason.
    security.sudo.extraRules = map (runAs: {
        users = [ "server" ];
        inherit runAs;
        commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }) ([ config.homelab.aiUser ] ++ lib.mapAttrsToList (_: s: s.user) config.homelab.stacks);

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
    environment.sessionVariables = { LIBVA_DRIVER_NAME = "iHD"; };

}