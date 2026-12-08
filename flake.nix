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

        plasma-manager = {
            url = "github:nix-community/plasma-manager";
            inputs.nixpkgs.follows = "nixpkgs";
            inputs.home-manager.follows = "home-manager";
        };

        nixos-vscode-server.url = "github:nix-community/nixos-vscode-server";

        quadlet-nix.url = "github:mirkolenz/quadlet-nix/v1";

        opencode-v2 = {
            url = "github:anomalyco/opencode/v2.0.32";
        };

        llm-agents.url = "github:numtide/llm-agents.nix";

        rust-skills = { url = "github:leonardomso/rust-skills"; flake = false; };

        private = {
            url = "git+ssh://git@github.com/yagohdezg/homelab-secrets.git";
            flake = false;
        };
    };

    outputs = { self, nixpkgs, sops-nix, nixos-apple-silicon, nixos-wsl, home-manager, plasma-manager, nixos-vscode-server, quadlet-nix, opencode-v2, llm-agents, rust-skills, private, ... }:
    let
        sopsModule = ({ ... }: {
            sops.defaultSopsFile = "${private}/secrets.yaml";
            sops.defaultSopsFormat = "yaml";
            sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
        });
    in {
        nixosConfigurations = {
            mac-mini = nixos-apple-silicon.inputs.nixpkgs.lib.nixosSystem {
                system = "aarch64-linux";
                specialArgs = { inherit private; };
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    nixos-apple-silicon.nixosModules.apple-silicon-support
                    ./config.nix
                    "${private}/private.nix"
                    ./homelab/mac-mini/configuration.nix
                    ./homelab/mac-mini/hardware-configuration.nix
                    ./modules/site.nix
                    ./modules/pihole.nix
                ];
            };

            server = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                specialArgs = { inherit private; };
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    ./config.nix
                    "${private}/private.nix"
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
                    ./modules/romm.nix
                    ./modules/opencloud.nix
                    ./modules/opencloud-mcp.nix
                    ./modules/backups.nix
                    ./modules/users.nix
                ];
            };

            local = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                specialArgs = {
                    inherit opencode-v2 llm-agents private;
                    skillSources = { inherit rust-skills; };
                };
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    nixos-wsl.nixosModules.default
                    home-manager.nixosModules.home-manager
                    nixos-vscode-server.nixosModules.default
                    ./config.nix
                    "${private}/private.nix"
                    ./local/wsl.nix
                ];
            };

            laptop = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                specialArgs = { inherit private; };
                modules = [
                    ./config.nix
                    "${private}/private.nix"
                    ./laptop/configuration.nix
                    sops-nix.nixosModules.sops
                    {
                        nixpkgs.overlays = [
                            (final: prev: {
                                antigravity-cli = llm-agents.packages.${final.stdenv.hostPlatform.system}.antigravity-cli;
                                claude-code = llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-code;
                            })
                        ];
                    }
                    home-manager.nixosModules.home-manager
                    {
                        home-manager.useGlobalPkgs = true;
                        home-manager.useUserPackages = true;
                        home-manager.backupFileExtension = "hm-backup";
                        home-manager.extraSpecialArgs = { skillSources = { inherit rust-skills; }; };
                        home-manager.sharedModules = [ plasma-manager.homeModules.plasma-manager ];
                        home-manager.users.yagohdezg = import ./laptop/home.nix;
                    }
                ];
            };
        };
    };
}
