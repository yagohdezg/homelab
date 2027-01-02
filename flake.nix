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

        llm-agents.url = "github:numtide/llm-agents.nix";

        darkline.url = "github:anomalyco/darkline/v1.8.1";
        darkline.inputs.nixpkgs.follows = "nixpkgs";

        hex = {
            url = "github:anomalyco/hex";
            inputs.nixpkgs.follows = "nixpkgs";
            inputs.home-manager.follows = "home-manager";
        };

        passt = { url = "git+https://passt.top/passt?ref=refs/tags/2026_12_23.4f22a85"; flake = false; };
        rust-skills = { url = "github:leonardomso/rust-skills"; flake = false; };
        janestreet-agent-skills = { url = "github:janestreet/agent_skills"; flake = false; };
        impeccable = { url = "github:pbakaus/impeccable"; flake = false; };

        private = {
            url = "git+ssh://git@github.com/yagohdezg/homelab-secrets.git";
            flake = false;
        };
    };

    outputs = { self, nixpkgs, sops-nix, nixos-apple-silicon, nixos-wsl, home-manager, plasma-manager, nixos-vscode-server, quadlet-nix, llm-agents, darkline, hex, passt, rust-skills, janestreet-agent-skills, impeccable, private, ... }:
    let
        sopsModule = ({ ... }: {
            sops.defaultSopsFile = "${private}/secrets.yaml";
            sops.defaultSopsFormat = "yaml";
            sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
        });
        skillSources = {
            inherit rust-skills;
            socratic-tutor = "${janestreet-agent-skills}/socratic-tutor";
            impeccable = "${impeccable}/.claude/skills/impeccable";
        };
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
                specialArgs = {
                    inherit private llm-agents skillSources;
                };
                modules = [
                    sops-nix.nixosModules.sops
                    sopsModule
                    ./config.nix
                    "${private}/private.nix"
                    ./homelab/server/configuration.nix
                    {
                        nixpkgs.overlays = [
                            (final: prev: {
                                passt = prev.passt.overrideAttrs { version = "2026_12_23.4f22a85"; src = passt; };
                            })
                        ];
                    }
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
                    ./modules/monitor.nix
                    ./modules/immich.nix
                    ./modules/open-webui.nix
                    ./modules/t3code.nix
                    ./modules/cv.nix
                    ./modules/food.nix
                    ./modules/romm.nix
                    ./modules/opencloud.nix
                    ./modules/wrath.nix
                    ./modules/backups.nix
                    ./modules/users.nix
                ];
            };

            local = nixpkgs.lib.nixosSystem {
                system = "x86_64-linux";
                specialArgs = {
                    inherit llm-agents private skillSources;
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
                            (final: prev:
                                let
                                    t3code = import ./lib/t3code.nix {
                                        inherit (final) lib;
                                        inherit llm-agents;
                                        system = final.stdenv.hostPlatform.system;
                                    };
                                in {
                                    antigravity-cli = llm-agents.packages.${final.stdenv.hostPlatform.system}.antigravity-cli;
                                    antigravity-hub = llm-agents.packages.${final.stdenv.hostPlatform.system}.antigravity-hub;
                                    claude-code = llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-code;
                                    claude-desktop = llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-desktop;
                                    opencode = llm-agents.packages.${final.stdenv.hostPlatform.system}.opencode;
                                    crypt = final.callPackage ./lib/crypt.nix { };
                                    darkline = darkline.packages.${final.stdenv.hostPlatform.system}.default;
                                    inherit t3code;
                                    t3code-desktop = t3code.desktop;
                                })
                        ];
                    }
                    home-manager.nixosModules.home-manager
                    {
                        home-manager.useGlobalPkgs = true;
                        home-manager.useUserPackages = true;
                        home-manager.backupFileExtension = "hm-backup";
                        home-manager.extraSpecialArgs = { inherit skillSources; };
                        home-manager.sharedModules = [
                            plasma-manager.homeModules.plasma-manager
                            hex.homeManagerModules.hex
                        ];
                        home-manager.users.yagohdezg = import ./laptop/home.nix;
                    }
                ];
            };
        };
    };
}
