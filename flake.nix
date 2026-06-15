{
    inputs = {
        nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
        # nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
        nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    };

    outputs = { self, nixpkgs, nixos-hardware, ... }:
    let
        rpiHost = "192.0.2.1";
        rpiUser = "rpi";
        onlyofficeJwtSecret = (import ./homelab/secrets/onlyoffice.nix).onlyofficeJwtSecret;
    in {
        nixosConfigurations = {
            rpi = nixpkgs.lib.nixosSystem {
                specialArgs = { inherit rpiUser rpiHost; };
                system = "aarch64-linux";
                modules = [
                    nixos-hardware.nixosModules.raspberry-pi-4
                    ./homelab/rpi/configuration.nix
                    ./homelab/rpi/site.nix
                ];
            };
            server = nixpkgs.lib.nixosSystem {
                specialArgs = { inherit rpiUser rpiHost onlyofficeJwtSecret; };
                system = "x86_64-linux";
                modules = [
                    ./homelab/server/configuration.nix
                    ./homelab/server/hardware-configuration.nix
                    ./homelab/server/mullvad.nix
                    ./homelab/server/drives.nix
                    ./homelab/server/nextcloud.nix
                    ./homelab/server/minecraft.nix
                    ./homelab/server/media_server.nix
                    ./homelab/server/ups.nix
                    ./homelab/server/observability/observability.nix
                    ./homelab/server/home-assistant.nix
                ];
            };
        }; 
    };
}