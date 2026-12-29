{ config, pkgs, private, ... }:

{
    imports = [
        ./hardware-configuration.nix
        ./modules/desktop.nix
        ./modules/airpods.nix
        ./modules/monodrive.nix
    ];

    # --- Boot: UEFI + systemd-boot on the ESP ---
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;
    boot.loader.systemd-boot.configurationLimit = 10;

    # --- Networking ---
    networking.hostName = "pc";
    networking.networkmanager.enable = true;

    networking.wg-quick.interfaces.pc = {
        configFile = config.sops.secrets."wireguard-pc".path;
        autostart = true;
    };

    # wg-quick resolves the peer endpoint hostname at start time, but
    # network-online.target can be reached before resolvconf has rewritten
    # /etc/resolv.conf. A nixos-rebuild switch restarts NetworkManager and
    # loses that race, and the oneshot unit has no retry, so the tunnel stays
    # down until it is restarted by hand. Order it after DNS and let it retry.
    # Bound the retries. A permanent failure (a missing secret, say) otherwise
    # respawns every 5s indefinitely and never settles into a failed state, so
    # `systemctl status` reports "activating" forever and nothing surfaces it.
    systemd.services.wg-quick-pc = {
        after = [ "nss-lookup.target" ];
        wants = [ "nss-lookup.target" ];
        startLimitIntervalSec = 300;
        startLimitBurst = 5;
        serviceConfig = {
            Restart = "on-failure";
            RestartSec = 5;
        };
    };

    # --- Locale / keyboard ---
    time.timeZone = config.homelab.timezone;
    i18n.defaultLocale = "en_GB.UTF-8";
    console.keyMap = "es";

    # --- Hardware ---
    hardware.enableRedistributableFirmware = true;
    hardware.graphics.enable = true;
    hardware.bluetooth.enable = true;
    hardware.bluetooth.powerOnBoot = true;
    zramSwap.enable = true;

    # --- User ---
    users.users.yagohdezg = {
        isNormalUser = true;
        extraGroups = [ "wheel" "networkmanager" ];
        hashedPasswordFile = config.sops.secrets."yagohdezg-password".path;
    };

    # --- Nix ---
    nix.settings.experimental-features = [ "nix-command" "flakes" ];
    nix.settings.trusted-users = [ "root" "yagohdezg" ];
    nix.settings.extra-substituters = [ "https://cache.numtide.com" ];
    nix.settings.extra-trusted-public-keys = [ "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" ];
    nixpkgs.config.allowUnfree = true;

    # The default NIX_PATH points at per-user channels, which do not exist on
    # this flake-only system. Tools such as the VS Code rust-analyzer extension
    # run `import <nixpkgs>` to patch their bundled binary, so make <nixpkgs>
    # resolve to the system's pinned nixpkgs instead.
    nix.nixPath = [ "nixpkgs=${pkgs.path}" ];

    # --- Packages ---
    environment.systemPackages = with pkgs; [
        age
        antigravity-cli   # the `agy` CLI, via the llm-agents flake input
        antigravity-hub
        claude-code
        claude-desktop
        crypt
        darkline
        discord
        firefox
        git
        gh
        ghostty
        keepassxc
        obsidian
        opencloud-desktop
        opencloud-desktop-shell-integration-dolphin
        opencloud-desktop-shell-integration-resources
        opencode
        sops
        spotify
        ssh-to-age
        t3code
        t3code-desktop
        tor-browser
        vim
        vlc
        vscode
        wl-clipboard
        xclip
        # Rust
        cargo
        gcc
        rustc
        rustfmt
        clippy
        rust-analyzer
        # Native build dependencies for Rust crates using ALSA/udev.
        pkg-config
        alsa-lib
        udev
    ];

    # ALSA and libudev keep their .pc files in the dev outputs. Point
    # pkg-config at those outputs so `cargo build` can find them.
    environment.sessionVariables.PKG_CONFIG_PATH = pkgs.lib.makeSearchPath "lib/pkgconfig" [
        pkgs.alsa-lib.dev
        pkgs.udev.dev
    ];

    # hidapi's bundled C source includes <libudev.h> without adding the
    # pkg-config include path; cc-rs reads CFLAGS, so pass the udev headers.
    environment.sessionVariables.CFLAGS = "-I${pkgs.udev.dev}/include";
    environment.sessionVariables.T3CODE_TELEMETRY_ENABLED = "false";
    environment.sessionVariables.T3CODE_OTEL_SDK_DISABLED = "true";
    environment.sessionVariables.OTEL_SDK_DISABLED = "true";
    environment.sessionVariables.DO_NOT_TRACK = "1";

    # --- Secrets ---
    sops = {
        defaultSopsFile = "${private}/laptop/secrets.yaml";
        defaultSopsFormat = "yaml";

        # The whole NixOS activation runs inside the initrd, before switch-root,
        # so sops decrypts while only the root subvol is mounted. /home is a
        # separate subvol mounted ~3s later in stage 2, which made a key under
        # ~/.ssh invisible and failed every secret -- taking down wg-quick-pc
        # and the user's hashedPasswordFile. This is not fixable by systemd
        # ordering; the key has to live on the root subvol, and /var does.
        # Same key material as ~/.ssh/sops_ed25519, converted with ssh-to-age;
        # it derives to the recipient already in .sops.yaml, so the secrets
        # themselves need no re-encryption.
        age.keyFile = "/var/lib/sops-nix/key.txt";

        # sops-nix otherwise derives sshKeyPaths from services.openssh.hostKeys,
        # which is populated even with openssh disabled, so it would try host
        # keys that do not exist here before falling back. Be explicit.
        age.sshKeyPaths = [ ];

        secrets.openrouter_api_key = {
            owner = "yagohdezg";
            group = "users";
            mode = "0400";
        };

        secrets."yagohdezg-password" = {
            neededForUsers = true;
            key = "yagohdezg_password_hash";
        };

        secrets."wireguard-pc" = {
            key = "wireguard_pc_conf";
        };
    };

    system.stateVersion = "26.05";
}
