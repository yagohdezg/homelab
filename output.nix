{ config, lib, pkgs, ... }:

{
    imports = [
        ./hardware-configuration.nix
        {% for feature in features %}
        {{ feature }}
        {% endfor %}
    ];

    # Use the systemd-boot EFI boot loader.
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    console.keyMap = "es";
    time.timeZone = "Europe/Madrid";

    users.users.server = {
        isNormalUser = true;
        extraGroups = [ "wheel" ];
        # hashedPassword = "REDACTED_PASSWORD_HASH";
        openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAA... user@host"
        ];
    };

    services.openssh.enable = true;

    environment.systemPackages = with pkgs; [
        vim
        git
        wget
        podman
    ];

    system.stateVersion = "24.11";
}