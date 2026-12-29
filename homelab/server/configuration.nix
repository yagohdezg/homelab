{ config, lib, pkgs, ... }:

{
    system.stateVersion = "24.11";

    nixpkgs.overlays = [
        (final: prev: {
            passt = if lib.versionAtLeast prev.passt.version "2026_12_23" then prev.passt else prev.passt.overrideAttrs (finalAttrs: _: {
                version = "2026_12_23.4f22a85";
                src = final.fetchurl {
                    url = "https://passt.top/passt/snapshot/passt-${finalAttrs.version}.tar.gz";
                    hash = "sha256-spgtD4bB6wAs3Hd3aOMttJW+K+gHru2GNmkvuieIjic=";
                };
            });
        })
    ];

    boot.loader.systemd-boot = {
        enable = true;
        configurationLimit = 5;
    };
    boot.loader.efi.canTouchEfiVariables = true;

    fileSystems."/".options = [ "noatime" ];

    zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 25;
        priority = 100;
    };

    boot.kernel.sysctl = {
        "net.core.default_qdisc" = "fq";
        "net.ipv4.tcp_congestion_control" = "bbr";
        "vm.swappiness" = 10;
        "vm.vfs_cache_pressure" = 50;
        "vm.dirty_background_ratio" = 5;
        "vm.dirty_ratio" = 15;
    };

    services.journald.settings.Journal = {
        SystemMaxUse = "500M";
    };

    console.keyMap = "es";
    time.timeZone = config.homelab.timezone;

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
            dates = "Sun *-*-* 06:30:00";
            options = "--delete-older-than 14d";
        };
        settings = {
            auto-optimise-store = true;
            trusted-users = [ "root" ];
            experimental-features = [ "nix-command" "flakes" ];
            extra-substituters = [ "https://cache.numtide.com" ];
            extra-trusted-public-keys = [ "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" ];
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
        extraGroups = [ "wheel" ];
        hashedPasswordFile = config.sops.secrets."passwords/server".path;
        openssh.authorizedKeys.keys = config.homelab.openssh.authorizedKeys;
    };

    security.sudo.extraRules = map (runAs: {
        users = [ "server" ];
        inherit runAs;
        commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }) ([ config.homelab.aiUser config.homelab.t3User ] ++ lib.mapAttrsToList (_: s: s.user) config.homelab.stacks);

    boot.blacklistedKernelModules = [ "xe" ];
    boot.kernelModules = [ "i915" ];

    hardware.graphics = {
        enable = true;
        extraPackages = with pkgs; [
            intel-media-driver
            intel-compute-runtime
            vpl-gpu-rt
        ];
    };
    environment.sessionVariables = { LIBVA_DRIVER_NAME = "iHD"; };

}
