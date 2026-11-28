{
    inputs = {
        nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

        sops-nix.url = "github:Mic92/sops-nix";
        sops-nix.inputs.nixpkgs.follows = "nixpkgs";

        nixos-apple-silicon.url = "github:tpwrules/nixos-apple-silicon";

        nixos-wsl.url = "github:nix-community/NixOS-WSL";
        nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

        home-manager.url = "github:nix-community/home-manager";
        home-manager.inputs.nixpkgs.follows = "nixpkgs";

        nixos-vscode-server.url = "github:nix-community/nixos-vscode-server";

        # Quadlet (rootless podman units without Home Manager)
        quadlet-nix = {
            url = "github:mirkolenz/quadlet-nix/v1";
            inputs.nixpkgs.follows = "nixpkgs";
        };

        # opencode v2. nixpkgs still ships the 1.x line, and the v2 derivation
        # (built from the upstream flake) provides the `opencode2` binary.
        #
        # Keep this input's own nixpkgs pin (no `follows`): the flake's
        # node_modules fixed-output hash and its bun patches are generated
        # against the bun/node it pins. Following nixpkgs moves bun and the hash
        # no longer matches, so the build fails.
        opencode-v2 = {
            url = "github:anomalyco/opencode/v2.0.32";
        };

        # Factory's droid CLI is an unfree prebuilt binary; numtide packages
        # and updates it daily. Keep its own nixpkgs pin so the binary cache
        # (cache.numtide.com) can substitute it.
        llm-agents.url = "github:numtide/llm-agents.nix";

        # Third-party agent skills, linked by local/agents/default.nix.
        rust-skills = { url = "github:leonardomso/rust-skills"; flake = false; };
    };

    outputs = { self, nixpkgs, sops-nix, nixos-apple-silicon, nixos-wsl, home-manager, nixos-vscode-server, quadlet-nix, opencode-v2, llm-agents, rust-skills, ... }:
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
            # switch mac-mini ends up compiling the kernel locally instead of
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
                    ./modules/pihole.nix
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
                    quadlet-nix.nixosModules.default
                    ./modules/storage.nix
                    ./homelab/server/drives.nix
                    ./modules/wireguard.nix
                    ./modules/mullvad.nix
                    ./modules/nextcloud.nix
                    ./modules/finance.nix
                    ./modules/mediaserver.nix
                    ./modules/storage-inventory.nix
                    ./modules/postgres-guard.nix
                    ./homelab/server/ups.nix
                    ./modules/observability.nix
                    ./modules/home-assistant.nix
                    ./modules/immich.nix
                    ./modules/open-webui.nix
                    ./modules/cv.nix
                    ./modules/food.nix
                    ./modules/users.nix
                ];
            };

            local = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                specialArgs = {
                    inherit opencode-v2 llm-agents;
                    skillSources = { inherit rust-skills; };
                };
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
