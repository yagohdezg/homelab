{
    inputs = {
        nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

        # Secrets
        sops-nix.url = "github:Mic92/sops-nix";
        sops-nix.inputs.nixpkgs.follows = "nixpkgs";

        # Apple Silicon (Mac Mini)
        nixos-apple-silicon.url = "github:tpwrules/nixos-apple-silicon";
    };

    outputs = { self, nixpkgs, sops-nix, nixos-hardware, nixos-apple-silicon, ... }:
    let
        macMiniHost = "192.0.2.1";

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
                    ./homelab/mac-mini/configuration.nix
                    ./homelab/mac-mini/hardware-configuration.nix
                    ./homelab/mac-mini/site.nix
                    ./homelab/mac-mini/llm.nix
                ];
            };

            server = nixpkgs.lib.nixosSystem {
                specialArgs = { inherit macMiniHost; };
                system = "x86_64-linux";
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    ./homelab/server/configuration.nix
                    ./homelab/server/hardware-configuration.nix
                    ./homelab/server/mullvad.nix
                    ./homelab/server/drives.nix
                    ./homelab/server/nextcloud.nix
                    ./homelab/server/sure.nix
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
