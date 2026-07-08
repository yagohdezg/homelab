{
    inputs = {
        nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

        # Secrets
        sops-nix.url = "github:Mic92/sops-nix";
        sops-nix.inputs.nixpkgs.follows = "nixpkgs";

        # Apple Silicon (Mac Mini)
        nixos-apple-silicon.url = "github:tpwrules/nixos-apple-silicon";

        # WSL (local)
        nixos-wsl.url = "github:nix-community/NixOS-WSL";
        nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

        # Home Manager
        home-manager.url = "github:nix-community/home-manager";
        home-manager.inputs.nixpkgs.follows = "nixpkgs";

        # VSCode Server
        nixos-vscode-server.url = "github:nix-community/nixos-vscode-server";
        nixos-vscode-server.inputs.nixpkgs.follows = "nixpkgs";
    };

    outputs = { self, nixpkgs, sops-nix, nixos-hardware, nixos-apple-silicon, nixos-wsl, home-manager, nixos-vscode-server, ... }:
    let
        sopsModule = ({ ... }: {
            sops.defaultSopsFile = ./secrets.yaml;
            sops.defaultSopsFormat = "yaml";
            sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
        });
    in {
        nixosConfigurations = {
            # Use nixos-apple-silicon's own pinned nixpkgs so the Asahi kernel
            # derivation hash matches what its CI builds and pushes to
            # nixos-apple-silicon.cachix.org; otherwise the hash differs and
            # switch_mac ends up compiling the kernel locally instead of
            # substituting it from the binary cache.
            mac-mini = nixos-apple-silicon.inputs.nixpkgs.lib.nixosSystem {
                system = "aarch64-linux";
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    nixos-apple-silicon.nixosModules.apple-silicon-support
                    ./config.nix
                    ./homelab/mac-mini/configuration.nix
                    ./homelab/mac-mini/hardware-configuration.nix
                    ./modules/site.nix
                    ./modules/llm.nix
                ];
            };

            server = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    ./config.nix
                    ./homelab/server/configuration.nix
                    ./homelab/server/hardware-configuration.nix
                    ./modules/mullvad.nix
                    ./modules/drives.nix
                    ./modules/nextcloud.nix
                    ./modules/sure.nix
                    ./modules/media_server.nix
                    ./modules/ups.nix
                    ./modules/observability/observability.nix
                    ./modules/home-assistant.nix
                ];
            };

            local = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    nixos-wsl.nixosModules.default
                    home-manager.nixosModules.home-manager
                    nixos-vscode-server.nixosModules.default
                    ./config.nix
                    ./local/wsl.nix
                ];
            };
        };
    };
}
