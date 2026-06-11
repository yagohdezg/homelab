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
    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    services.vscode-server.enable = true;
    programs.nix-ld.enable = true;
    environment.systemPackages = with pkgs; [
        jq vim git zip wget unzip xclip ffmpeg podman podman-compose openssl
        bun nodejs_20
        uv python314
    ];

    users.users.azazel = {
        isNormalUser = true;
        extraGroups = [ "wheel" "audio" "podman" ];
        hashedPassword = "REDACTED_PASSWORD_HASH";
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
                alias la="ls -la"
                alias encrypt='read -s -p "Enter password: " password; hash=$(echo -n "$password" | openssl dgst -sha256 | awk "{print \$2}"); echo -n "$hash" | xclip -selection clipboard; echo '
                alias switch_server="nixos-rebuild switch --flake .#server --target-host server@192.0.2.2 --sudo"
                alias switch_rpi="nixos-rebuild switch --flake .#rpi --target-host rpi@192.0.2.1 --sudo"

                export PATH="$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
            '';
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}