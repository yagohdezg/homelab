{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
in {
    # Boot — Apple Silicon uses systemd-boot via U-Boot/m1n1; never touch EFI vars
    # boot.kernelPackages is set by nixos-apple-silicon's apple-silicon-support module
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = false;
    # m1n1's EFI variable store is read-only; canTouchEfiVariables=false only
    # adds --no-variables to bootctl, but bootctl still does an EFI variable
    # write elsewhere (e.g. random-seed bookkeeping) and hard-fails with
    # "Failed to create EFI Boot variable entry: Read-only file system".
    # --graceful makes bootctl ignore that failure instead of aborting switch.
    boot.loader.systemd-boot.graceful = true;

    # Asahi firmware was extracted by the installer into /boot/asahi and persists
    # there across reboots. Disabling extraction avoids the path being evaluated
    # on the local machine during remote builds (where /boot/asahi doesn't exist).
    # WiFi/BT/GPU won't work but this is a headless ethernet server.
    hardware.asahi.enable = true;
    hardware.asahi.extractPeripheralFirmware = false;

    boot.tmp.useTmpfs = true;
    boot.tmp.tmpfsSize = "50%";
    zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 50;
    };

    # Networking
    networking.hostName = cfg.hosts.mac-mini.hostName;
    console.keyMap = "es";
    time.timeZone = cfg.timezone;
    networking.useDHCP = lib.mkDefault true;
    networking.firewall.allowedTCPPorts = [ 22 ];
    # node_exporter is only scraped by Prometheus on server across the tunnel.
    networking.firewall.interfaces.wg0.allowedTCPPorts = [ 9100 ];

    # IP forwarding for WireGuard NAT
    boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

    networking.firewall.extraCommands = ''
        iptables -t nat -A POSTROUTING -s ${cfg.wireguard.subnet} -o end0 -j MASQUERADE
    '';

    # WireGuard — same peers as RPi, Mac Mini takes over 10.100.0.1
    sops.secrets."wireguard/mac_private_key" = {};

    networking.wireguard.interfaces.wg0 = {
        privateKeyFile = config.sops.secrets."wireguard/mac_private_key".path;
        ips = [ "${cfg.wireguard.macMiniIp}" ];
        listenPort = 51820;
        peers = [
            {
                publicKey = "REDACTED_WG_PUBLIC_KEY";
                allowedIPs = [ "10.100.0.2/32" ];
            }
            {
                publicKey = "REDACTED_WG_PUBLIC_KEY";
                allowedIPs = [ "10.100.0.3/32" ];
            }
            {
                publicKey = "REDACTED_WG_PUBLIC_KEY";
                allowedIPs = [ "10.100.0.4/32" ];
            }
            {
                publicKey = "REDACTED_WG_PUBLIC_KEY";
                allowedIPs = [ "10.100.0.5/32" ];
            }
            {
                publicKey = "REDACTED_WG_PUBLIC_KEY";
                allowedIPs = [ "10.100.0.6/32" ];
            }
        ];
    };

    services.fail2ban = {
        enable = true;
        bantime = "24h";
        maxretry = 3;
        jails = {
            sshd.settings = {
                enabled = true;
                maxretry = 3;
            };
            nginx-http-auth.settings = {
                enabled = true;
                filter = "nginx-http-auth";
                maxretry = 5;
            };
            nginx-botsearch.settings = {
                enabled = true;
                maxretry = 5;
            };
        };
    };

    # SSH — listens on LAN IP so nixos-rebuild --target-host always works
    services.openssh = {
        enable = true;
        settings = {
            PasswordAuthentication = false;
            PermitRootLogin = "prohibit-password";
            KbdInteractiveAuthentication = false;
            MaxAuthTries = 3;
            MaxSessions = 5;
            ClientAliveInterval = 300;
            ClientAliveCountMax = 2;
        };
    };

    users.mutableUsers = false;
    users.users.server = {
        isNormalUser = true;
        extraGroups = [ "wheel" "networkmanager" ];
        openssh.authorizedKeys.keys = config.homelab.openssh.authorizedKeys;
    };

    security.sudo.wheelNeedsPassword = false;
    security.sudo.extraRules = [{
        users = [ "server" ];
        commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }];
    # users.users.root.openssh.authorizedKeys.keys = config.homelab.openssh.authorizedKeys;

    nix = {
        gc = {
            automatic = true;
            dates = "weekly";
            options = "--delete-older-than 7d";
        };
        settings = {
            auto-optimise-store = true;
            trusted-users = [ "server" ];
            experimental-features = [ "nix-command" "flakes" ];
            substituters = [
                "https://cache.nixos.org"
                "https://nix-community.cachix.org"
                "https://nixos-apple-silicon.cachix.org"
            ];
            trusted-public-keys = [
                "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
                "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
                "nixos-apple-silicon.cachix.org-1:8psDu5SA5dAD7qA0zMy5UT292TxeEPzIz8VVEr2Js20="
            ];
        };
    };

    environment.systemPackages = with pkgs; [
        git vim curl
        uv python3
    ];

    # Observability — node_exporter scraped by server's Prometheus
    services.prometheus.exporters.node = {
        enable = true;
        port = 9100;
        listenAddress = "0.0.0.0";
        enabledCollectors = [ "systemd" "netdev" "filesystem" "cpu" "meminfo" ];
    };

    documentation.enable = false;
    documentation.nixos.enable = false;

    # Set to the NixOS version active at install time; do not change after first boot
    system.stateVersion = "25.11";
}
