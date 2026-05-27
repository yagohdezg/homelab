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
    # virtualisation.docker = {
    #     enable = true;
    #     enableOnBoot = true;
    #     autoPrune.enable = true;
    # };

    # programs.direnv = {
    #     enable = true;
    #     nix-direnv.enable = true;
    # };

    nixpkgs.config.allowUnfree = true;
    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      # Required for WSL: kernel rejects Nix's seccomp BPF programs.
      # sandbox controls chroot isolation; filter-syscalls is a separate
      # seccomp filter applied to builders even when sandbox = false.
      sandbox = false;
      filter-syscalls = false;
      trusted-users = [ "root" "azazel" ];
    };

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    nix.distributedBuilds = true;
    nix.buildMachines = [{
        hostName = "localhost";
        systems = [ "x86_64-linux" "aarch64-linux" ];
        maxJobs = 4;
        supportedFeatures = [ "nixos-test" "benchmark" "big-parallel" "kvm" ];
    }];

    services.pipewire = {
        enable = true;
        alsa.enable = true;
        pulse.enable = true;
    };
    security.rtkit.enable = true;
	services.vscode-server.enable = true;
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
        direnv

        rustc
        cargo
        rustfmt
        clippy
        rust-analyzer

        jq
        vim
        git
        bun
        nodejs_20
        nut
	    zip
        wget
        unzip
        xclip
        podman
        podman-compose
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
        extraGroups = [ "wheel" "audio" "podman" ];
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
                alias switch_server="sudo nixos-rebuild --flake .#server --target-host server@192.0.2.2 --use-remote-sudo switch"
                alias switch_rpi="sudo nixos-rebuild --flake .#rpi --target-host rpi@192.0.2.1 --sudo switch"
                alias deploy_server="nix run .#deploy-rs -- .#server"
                alias deploy_rpi="nix run .#deploy-rs -- .#rpi"
                alias deploy_all="nix run .#deploy-rs -- .#rpi .#server"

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

                export PATH="$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
            '';
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}
