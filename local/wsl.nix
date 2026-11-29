{ config, lib, pkgs, opencode-v2, llm-agents, skillSources, ... }:

let
    NIXOS_VERSION = "25.11";
    opencode = opencode-v2.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
        # Upstream flake bug (anomalyco/opencode#55491): the src fileset in
        # nix/node_modules.nix omits the repo-root script/ dir, but
        # packages/cli/script/build.ts imports ../../../script/native-arch.
        # script/ is not a bun workspace, so this does not change the
        # installed node_modules tree (or its hash).
        postPatch = (old.postPatch or "") + ''
            cp -R ${opencode-v2.outPath}/script ./script
        '';
    });

    user = config.users.users.azazel;
    droid = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.droid;
    claude-code = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;
    antigravity-cli = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli;

    # droid resolves apiKeyHelper at request time; a script keeps it working
    # whether the helper is shelled out or exec'd directly.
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

    # `nix.gc` only exposes time-based `nix-collect-garbage` flags, so an exact
    # "present + last" policy needs the generations deleted first. `+2` keeps the
    # two newest system generations; the following collection then drops the
    # now-unreferenced store paths.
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
        ];
        trusted-public-keys = [
            "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
            "nixos-apple-silicon.cachix.org-1:8psDu5SA5dAD7qA0zMy5UT292TxeEPzIz8VVEr2Js20="
        ];
    };

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    services.vscode-server.enable = true;
    programs.nix-ld.enable = true;
    programs.direnv.enable = true;
    environment.systemPackages = with pkgs; [
        jq vim git zip wget unzip xclip ffmpeg podman podman-compose openssl duckdb
        sops ssh-to-age age
        gh bun nodejs hcloud awscli2 python3Packages.huggingface-hub
        opencode droid claude-code antigravity-cli
        uv python314
        cargo rustc clippy rustfmt gcc pkg-config just
    ];
    
    sops.age.keyFile = "/etc/sops/age/keys.txt";
    sops.age.sshKeyPaths = lib.mkForce [];
    sops.secrets."wsl/hashed_password" = {
        neededForUsers = true;
    };
    # DROID reads this at request time via apiKeyHelper (see the custom model
    # below), so the key never lands in the Nix store or the settings file.
    sops.secrets."openrouter/api_key" = {
        owner = "azazel";
        mode = "0400";
    };
    # qBittorrent Web API key for ~/git/tests/torrents/torrents.py, exported
    # as QB_API_KEY by the bash initExtra below.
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

        # DROID's BYOK config. `apiKeyHelper` is resolved per request, so the
        # sops secret stays in /run/secrets instead of being baked into the
        # store. droid may want to rewrite this file from /settings; if that
        # matters, move it to a writable home.activation copy.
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
            # 1M-line cap on disk; the in-memory window stays at 100k so each
            # shell start doesn't parse the whole file.
            historySize = 100000;
            historyFileSize = 1000000;
            historyControl = [ "ignoredups" ];
            initExtra = ''
                # Flush every command immediately, so a SIGKILLed shell or a
                # WSL teardown loses nothing; histappend keeps it duplicate-free.
                PROMPT_COMMAND="history -a''${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
                HISTTIMEFORMAT='%F %T '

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

                # Add your custom bash aliases and settings
                export EDITOR=vim
                export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.bun/bin:$PATH"
                # Helper scripts kept in ~/scripts (excel_remove_password, ...)
                case ":$PATH:" in
                    *":$HOME/scripts:"*) ;;
                    *) export PATH="$HOME/scripts:$PATH" ;;
                esac
                if [ -r ${config.sops.secrets."qbit/apikey".path} ]; then
                    export QB_API_KEY="$(< ${config.sops.secrets."qbit/apikey".path})"
                fi
                export SOPS_AGE_KEY="$(nix-shell -p ssh-to-age --run "ssh-to-age -private-key -i $HOME/.ssh/id_ed25519" 2>/dev/null)"

                alias la="ls -la"
                alias encrypt='read -s -p "Enter password: " password; hash=$(echo -n "$password" | openssl dgst -sha256 | awk "{print \$2}"); echo -n "$hash" | xclip -selection clipboard; echo '
                # Deploy to a host: switch <server|mac-mini|local> (tab-completes)
                switch() {
                    local host="$1"
                    local flake="$HOME/git/homelab"
                    case "$host" in
                        server)
                            # `--ask-elevate-password` so the remote sudo can
                            # prompt (NIX_SSHOPTS='-t' is rejected by
                            # nixos-rebuild-ng and gets no TTY anyway).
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
