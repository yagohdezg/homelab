{ config, lib, pkgs, ... }:

let 
    NIXOS_VERSION = "24.11";
in {
    imports = [
        ./hardware-configuration.nix
        ((builtins.fetchTarball "https://github.com/nix-community/home-manager/archive/release-${NIXOS_VERSION}.tar.gz") + "/nixos")
        {% for file in base_files %}
        ./{{ file }}.nix
        {% endfor %}
        {% for feature in features %}
        ./{{ feature }}.nix
        {% endfor %}
    ];

    # Use the systemd-boot EFI boot loader.
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    console.keyMap = "es";
    time.timeZone = "Europe/Madrid";

    virtualisation.containers.enable = true;
    virtualisation.docker.enable = true;
    # virtualisation.oci-containers.backend = "podman";
    # virtualisation.podman.enable = true;
    # virtualisation.podman.dockerCompat = true;
    # virtualisation.podman.autoPrune.enable = true;

    networking.firewall.enable = true;

    users.users.server.linger = true;
    users.users.server = {
        uid = 1000;
        isNormalUser = true;
        extraGroups = [ "wheel" "docker" ];
        hashedPassword = "REDACTED_PASSWORD_HASH";
        openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAA... user@host"
        ];
    };

    home-manager.users.server = {
        home.stateVersion = "${NIXOS_VERSION}";
        home.file."docker-start.sh" = {
            text = ''
            wd=$(dirname $0)
            build_dir="$wd/build/$1"
            docker_dir="$wd/docker"

            mkdir -p "$build_dir"
            cp "$docker_dir/$1-dockerfile" $build_dir --no-preserve=mode
            cp "$docker_dir/$1-compose.yml" $build_dir --no-preserve=mode

            ${pkgs.docker}/bin/docker compose -f "$build_dir/$1-compose.yml" -p $1 up --build
            '';
        };
    };

    services.openssh.enable = true;

    environment.systemPackages = with pkgs; [
        vim
        git
        wget
        speedtest-cli

        docker
        docker-compose
    ];

    services.cockpit = {
        enable = true;
        port = 9090;
        settings = {
            WebService = {
                AllowUnencrypted = true;
            };
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}