{ config, lib, pkgs, ... }:

let
    NIXOS_VERSION = "25.11";
in {
    imports = [
        ./nvidia.nix
    ];    

    wsl = {
        enable = true;
        defaultUser = "azazel";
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
        sops ssh-to-age age
        bun nodejs opencode hcloud
        uv python314 gh
        python3Packages.huggingface-hub
    ];

    sops.age.keyFile = "/etc/sops/age/keys.txt";
    sops.age.sshKeyPaths = lib.mkForce [];
    sops.secrets."wsl/hashed_password" = {
        neededForUsers = true;
    };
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
                export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
                export SOPS_AGE_KEY="$(nix-shell -p ssh-to-age --run "ssh-to-age -private-key -i $HOME/.ssh/id_ed25519" 2>/dev/null)"

                alias la="ls -la"
                alias encrypt='read -s -p "Enter password: " password; hash=$(echo -n "$password" | openssl dgst -sha256 | awk "{print \$2}"); echo -n "$hash" | xclip -selection clipboard; echo '
                # Deploy to a host: switch <server|mac-mini|local> (tab-completes)
                switch() {
                    local host="$1"
                    local flake="$HOME/git/homelab"
                    case "$host" in
                        server)
                            # `--ask-elevate-password` so the remote sudo can
                            # prompt (NIX_SSHOPTS='-t' is rejected by
                            # nixos-rebuild-ng and gets no TTY anyway).
                            NIX_SSHOPTS='-o StrictHostKeyChecking=accept-new' \
                                nixos-rebuild switch --flake "$flake#server" \
                                --target-host server@${config.homelab.wireguard.serverAddress} \
                                --build-host server@${config.homelab.wireguard.serverAddress} \
                                --elevate=sudo --ask-elevate-password
                            ;;
                        mac-mini)
                            NIX_SSHOPTS='-o StrictHostKeyChecking=accept-new' \
                                nixos-rebuild switch --flake "$flake#mac-mini" \
                                --target-host server@${config.homelab.wireguard.macMiniAddress} \
                                --build-host server@${config.homelab.wireguard.macMiniAddress} --sudo
                            ;;
                        local)
                            nixos-rebuild switch --flake "$flake#local" --sudo
                            ;;
                        *)
                            echo "usage: switch <server|mac-mini|local>" >&2
                            return 1
                            ;;
                    esac
                }
                complete -W "server mac-mini local" switch
            '';
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}
