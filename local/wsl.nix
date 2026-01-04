{ config, lib, pkgs, ... }:

let
    NIXOS_VERSION = "25.05";
    unstable = import <nixos-unstable> {};
in {
    imports = [
        # include NixOS-WSL modules
        <nixos-wsl/modules>
        ((builtins.fetchTarball "https://github.com/nix-community/home-manager/archive/release-${NIXOS_VERSION}.tar.gz") + "/nixos")
        ./nvidia.nix
    ];    

    wsl = {
        enable = true;
        defaultUser = "azazel";
        docker-desktop.enable = true;
    };

    virtualisation.docker = {
        enable = true;
        enableOnBoot = true;
        autoPrune.enable = true;
    };

    nixpkgs.config.allowUnfree = true;
    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    programs.nix-ld.enable = true;
    environment.systemPackages = with pkgs; [
        unstable.gdal
        
        gcc
        gnumake
        cmake
        clang
        pkg-config
        protobuf
        protobufc
        zlib

        rustc
        cargo
        rustfmt
        clippy

        jq
        vim
        git
        bun
        nut
	    zip
        wget
        unzip
        xclip
       	yt-dlp
        ffmpeg
        openssl
        usbutils
        python312
        python312Packages.uv
        python312Packages.pip
    ];

    users.users.azazel = {
        isNormalUser = true;
        extraGroups = ["wheel"];
        hashedPassword = "REDACTED_PASSWORD_HASH";
    };

    home-manager.backupFileExtension = "backup";

    home-manager.users.azazel = {
        home.stateVersion = "${NIXOS_VERSION}";
        programs.bash = {
            enable = true;
            initExtra = ''
                # Add your custom bash aliases and settings
                alias la="ls -la"
                alias encrypt='read -s -p "Enter password: " password; hash=$(echo -n "$password" | openssl dgst -sha256 | awk "{print \$2}"); echo -n "$hash" | xclip -selection clipboard; echo '
                alias switch_server="sudo nixos-rebuild -I nixos-config=./homelab/server/configuration.nix --build-host server@192.0.2.2 --target-host server@192.0.2.2 --use-remote-sudo switch"
                alias switch_rpi="sudo nixos-rebuild -I nixos-config=./homelab/rpi/configuration.nix --build-host rpi@192.0.2.1 --target-host rpi@192.0.2.1 --use-remote-sudo switch"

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
                alias test="echo ${ toString config.users.users.azazel.uid }:${ toString config.users.groups.users.gid }"
            '';
        };
        home.file.".vscode-server/server-env-setup" = {
            text = ''
            # This shell script is run before checking for vscode version updates.
            # If a newer version is downloaded, this script won't patch that version,
            # resulting in error. Therefore retry is required to patch it.

            echo "== '~/.vscode-server/server-env-setup' SCRIPT START =="

            # Make sure that basic commands are available
            PATH=$PATH:/run/current-system/sw/bin/

            # This shell script uses nixpkgs branch from OS version.
            # If you want to change this behavior, change environment variable below.
            #   e.g. NIXOS_VERSION=unstable
            NIXOS_VERSION=$(nixos-version | cut -c 1-5)
            echo "NIXOS_VERSION detected as \"$NIXOS_VERSION\""

            NIXPKGS_BRANCH=nixos-$NIXOS_VERSION
            PKGS_EXPRESSION=nixpkgs/$NIXPKGS_BRANCH#pkgs

            # Get directory where this shell script is located
            VSCODE_SERVER_DIR="$( cd "$( dirname "''${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
            echo "Got vscode directory : $VSCODE_SERVER_DIR"
            echo "If the directory is incorrect, you can hardcode it on the script."

            echo "Patching nodejs binaries..."
            nix shell $PKGS_EXPRESSION.patchelf $PKGS_EXPRESSION.stdenv.cc -c bash -c "
                for versiondir in $VSCODE_SERVER_DIR/bin/*/; do
                    # Currently only "libstdc++.so.6" needs to be patched
                    patchelf --set-interpreter \"\$(cat \$(nix eval --raw $PKGS_EXPRESSION.stdenv.cc)/nix-support/dynamic-linker)\" --set-rpath \"\$(nix eval --raw $PKGS_EXPRESSION.stdenv.cc.cc.lib)/lib/\" \"\$versiondir\"\"node_modules/node-pty/build/Release/spawn-helper\"
                    patchelf --set-interpreter \"\$(cat \$(nix eval --raw $PKGS_EXPRESSION.stdenv.cc)/nix-support/dynamic-linker)\" --set-rpath \"\$(nix eval --raw $PKGS_EXPRESSION.stdenv.cc.cc.lib)/lib/\" \"\$versiondir\"\"node\"
                done
            "

            echo "== '~/.vscode-server/server-env-setup' SCRIPT END =="
            '';
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}
