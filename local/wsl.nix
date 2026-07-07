{ config, lib, pkgs, ... }:

let
    NIXOS_VERSION = "25.11";
    unstable = import <nixos-unstable> {};
in {
    imports = [
        # include NixOS-WSL modules
        <nixos-wsl/modules>
        ((builtins.fetchTarball "https://github.com/nix-community/home-manager/archive/release-${NIXOS_VERSION}.tar.gz") + "/nixos")
        (fetchTarball "https://github.com/nix-community/nixos-vscode-server/tarball/master")
        ./nvidia.nix
    ];    

    wsl = {
        enable = true;
        defaultUser = config.homelab.user or "azazel";
        docker-desktop.enable = true;
    };

    virtualisation.containers.enable = true;
    virtualisation.podman = {
        enable = true;
        defaultNetwork.settings.dns_enabled = true;
    };
    systemd.user.sockets.podman.enable = true;

    nixpkgs.config.allowUnfree = true;
    nix.settings = {
        experimental-features = [ "nix-command" "flakes" ];
        trusted-users = [ "root" "@wheel" ];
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

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    services.vscode-server.enable = true;
    programs.nix-ld.enable = true;
    environment.systemPackages = with pkgs; [
        jq vim git zip wget unzip xclip ffmpeg podman podman-compose openssl
        bun nodejs_20
        uv python314 gh
    ];

    users.users.azazel = {
        isNormalUser = true;
        extraGroups = [ "wheel" "audio" "podman" ];
        hashedPasswordFile = config.sops.secrets."wsl/hashed_password".path;
    };

    home-manager.backupFileExtension = "backup";

    home-manager.users.azazel = {
        home.stateVersion = "${NIXOS_VERSION}";
        programs.bash = {
            enable = true;
            initExtra = ''
                # Color CLI and add git support
                NO_FORMAT="\[\033[0m\]"
                PINK="\[\e[38;5;197m\]"
                LILAC="\[\e[38;5;169m\]"
                GREEN="\[\e[38;5;35m\]"
                GOLD="\[\e[38;5;214m\]"
                CYAN="\[\e[38;5;75m\]"

                git_prompt() {
                    branch=$(git symbolic-ref --short HEAD 2>/dev/null || git describe --tags --exact-match 2>/dev/null)
                    if [[ -n "$branch" ]]; then
                            echo "[$branch] "
                    fi
                }

                PS1="$GREEN$PINK\u$LILAC@$GOLD\h: $CYAN\w $LILAC\$(git_prompt)$NO_FORMAT\$ "

                # Add your custom bash aliases and settings
                export EDITOR=vim
                export PATH="$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"

                alias la="ls -la"
                alias encrypt='read -s -p "Enter password: " password; hash=$(echo -n "$password" | openssl dgst -sha256 | awk "{print \$2}"); echo -n "$hash" | xclip -selection clipboard; echo '
                alias switch_server="nixos-rebuild switch --flake .#server --target-host server@${config.homelab.hosts.server.ip} --sudo"
                alias switch_mac="nixos-rebuild switch --flake .#mac-mini --target-host server@${config.homelab.wireguard.macMiniIp} --sudo"
            '';
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}