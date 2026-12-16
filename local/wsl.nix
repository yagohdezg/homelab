{ config, lib, pkgs, llm-agents, skillSources, ... }:

let
    NIXOS_VERSION = "25.11";
    user = config.users.users.azazel;
    opencode = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode;
    droid = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.droid;
    claude-code = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;
    antigravity-cli = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli;
    t3code = import ../lib/t3code.nix {
        inherit lib llm-agents;
        system = pkgs.stdenv.hostPlatform.system;
    };

    droidApiKey = pkgs.writeShellScript "droid-openrouter-key" ''
        exec ${pkgs.coreutils}/bin/cat /run/secrets/openrouter/api_key
    '';
in {
    imports = [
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

    systemd.services.nix-gc-keep-two = {
        description = "Keep the two newest system generations and garbage-collect";
        startAt = "weekly";
        path = [ config.nix.package ];
        script = ''
            nix-env -p /nix/var/nix/profiles/system --delete-generations +2
            nix-collect-garbage
        '';
    };

    nixpkgs.config.allowUnfree = true;
    nix.settings = {
        experimental-features = [ "nix-command" "flakes" ];
        trusted-users = [ "root" "@wheel" ];
        substituters = [
            "https://cache.nixos.org"
            "https://nix-community.cachix.org"
            "https://nixos-apple-silicon.cachix.org"
            "https://cache.numtide.com"
        ];
        trusted-public-keys = [
            "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
            "nixos-apple-silicon.cachix.org-1:8psDu5SA5dAD7qA0zMy5UT292TxeEPzIz8VVEr2Js20="
            "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        ];
    };

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    services.vscode-server.enable = true;
    programs.nix-ld.enable = true;
    programs.direnv.enable = true;
    environment.systemPackages = with pkgs; [
        jq vim git zip wget unzip xclip wl-clipboard ffmpeg podman podman-compose openssl duckdb poppler-utils
        sops ssh-to-age age
        gh bun nodejs hcloud awscli2 python3Packages.huggingface-hub
        opencode droid claude-code antigravity-cli t3code
        uv python314
        cargo rustc clippy rustfmt gcc pkg-config just
    ];
    
    environment.sessionVariables = {
        T3CODE_TELEMETRY_ENABLED = "false";
        T3CODE_OTEL_SDK_DISABLED = "true";
        OTEL_SDK_DISABLED = "true";
        DO_NOT_TRACK = "1";
    };

    sops.age.keyFile = "/etc/sops/age/keys.txt";
    sops.age.sshKeyPaths = lib.mkForce [];
    sops.secrets."wsl/hashed_password" = {
        neededForUsers = true;
    };
    sops.secrets."openrouter/api_key" = {
        owner = "azazel";
        mode = "0400";
    };
    sops.secrets."qbit/apikey" = {
        owner = "azazel";
        mode = "0400";
    };
    users.users.azazel = {
        isNormalUser = true;
        extraGroups = [ "wheel" "audio" "podman" ];
        hashedPasswordFile = config.sops.secrets."wsl/hashed_password".path;
    };

    home-manager.backupFileExtension = "backup";
    home-manager.extraSpecialArgs = { inherit skillSources; };

    home-manager.users.azazel = {
        imports = [ ./agents ];
        home.stateVersion = "${NIXOS_VERSION}";

        home.file.".factory/settings.json".text = builtins.toJSON {
            customModels = [
                {
                    model = "deepseek/deepseek-v4.1-flash-1017";
                    displayName = "DeepSeek V4.1 Flash (OpenRouter)";
                    baseUrl = "https://openrouter.ai/api/v1";
                    provider = "generic-chat-completion-api";
                    maxOutputTokens = 16384;
                    apiKeyHelper = "${droidApiKey}";
                }
            ];
        };
        programs.bash = {
            enable = true;
            historySize = 100000;
            historyFileSize = 1000000;
            historyControl = [ "ignoredups" ];
            initExtra = ''
                PROMPT_COMMAND="history -a''${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
                HISTTIMEFORMAT='%F %T '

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

                export EDITOR=vim
                export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
                case ":$PATH:" in
                    *":$HOME/scripts:"*) ;;
                    *) export PATH="$HOME/scripts:$PATH" ;;
                esac
                if [ -r ${config.sops.secrets."qbit/apikey".path} ]; then
                    export QB_API_KEY="$(< ${config.sops.secrets."qbit/apikey".path})"
                fi
                sops() {
                    SOPS_AGE_KEY="$(ssh-to-age -private-key -i "$HOME/.ssh/id_ed25519" 2>/dev/null)" command sops "$@"
                }

                alias la="ls -la"
                alias encrypt='read -s -p "Enter password: " password; hash=$(echo -n "$password" | openssl dgst -sha256 | awk "{print \$2}"); echo -n "$hash" | xclip -selection clipboard; echo '
                switch() {
                    local host="$1"
                    local flake="$HOME/git/homelab"
                    case "$host" in
                        server)
                            NIX_SSHOPTS='-o StrictHostKeyChecking=accept-new' \
                                nixos-rebuild switch --flake "$flake#server" \
                                --target-host server@${config.homelab.wireguard.serverAddress} \
                                --build-host server@${config.homelab.wireguard.serverAddress} \
                                --elevate=sudo --ask-elevate-password
                            ;;
                        mac-mini)
                            NIX_SSHOPTS='-o StrictHostKeyChecking=accept-new' \
                                nixos-rebuild switch --flake "$flake#mac-mini" \
                                --target-host server@${config.homelab.wireguard.macMiniAddress} \
                                --build-host server@${config.homelab.wireguard.macMiniAddress} --sudo
                            ;;
                        local)
                            nixos-rebuild switch --flake "$flake#local" --sudo
                            ;;
                        *)
                            echo "usage: switch <server|mac-mini|local>" >&2
                            return 1
                            ;;
                    esac
                }
                complete -W "server mac-mini local" switch
            '';
        };
    };

    system.stateVersion = "${NIXOS_VERSION}";
}
