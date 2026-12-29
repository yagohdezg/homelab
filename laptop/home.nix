{ osConfig, ... }:

{
    imports = [ ../local/agents ];

    home.username = "yagohdezg";
    home.homeDirectory = "/home/yagohdezg";
    home.stateVersion = "26.05";

    home.sessionVariables.SOPS_EDITOR = "vim";

    # Default browser for links opened from other applications.
    xdg.configFile."mimeapps.list".force = true;
    xdg.mimeApps = {
        enable = true;
        defaultApplications = {
            "application/pdf" = "anomaly.darkline.desktop";
            "text/html" = "firefox.desktop";
            "application/xhtml+xml" = "firefox.desktop";
            "x-scheme-handler/http" = "firefox.desktop";
            "x-scheme-handler/https" = "firefox.desktop";
            "x-scheme-handler/about" = "firefox.desktop";
            "x-scheme-handler/unknown" = "firefox.desktop";
        };
    };

    programs.git = {
        enable = true;
        settings.user = {
            name = "yagohdezg";
            email = "122280345+yagohdezg@users.noreply.github.com";
        };
    };

    # Load per-project .envrc files (e.g. `use flake` in the billing repo).
    # nix-direnv caches the flake dev shell so entering a directory is fast.
    programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
    };

    programs.hex = {
        enable = true;
        autostart = true;
    };

    programs.bash = {
        enable = true;
        initExtra = ''
          # Define colors
          LIGHT_RED='\033[1;91m' # Light Red
          LIGHT_GREEN='\033[1;92m' # Light Green
          LIGHT_PURPLE='\033[1;95m' # Light Purple
          GRAY='\033[0;37m'
          NC='\033[0m' # No Color

          get_git_branch() {
              branch_name=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
              if [ $? -ne 0 ]; then
                  echo ""
              else
                  echo " [$branch_name]"
              fi
          }

          PS1="\[$LIGHT_RED\]\u\[$NC\]@\[$LIGHT_GREEN\]\h\[$NC\]:\[$GRAY\]\w\[$LIGHT_PURPLE\]\$(get_git_branch) \[$NC\]\$ "

          export PS1 LIGHT_RED LIGHT_GREEN GRAY NC

          encrypt() {
              read -sp "Encrypt string: " input_string
              echo
              local hash
              hash=$(printf '%s' "$input_string" | sha256sum | awk '{print $1}')
              if [ -n "$WAYLAND_DISPLAY" ] && command -v wl-copy >/dev/null 2>&1; then
                  printf '%s' "$hash" | wl-copy
              else
                  printf '%s' "$hash" | xclip -selection clipboard
              fi
          }

          alias ll="ls -lart"

          export PATH="$HOME/.local/bin:$PATH"

          export SOPS_AGE_KEY_CMD="ssh-to-age -private-key -i $HOME/.ssh/sops_ed25519"
          export SOPS_EDITOR=vim

          # Deploy to a host: switch <server|mac-mini|laptop> (tab-completes)
          switch() {
              local host="$1"
              local flake="$HOME/git/homelab"
              case "$host" in
                  server)
                      NIX_SSHOPTS='-o StrictHostKeyChecking=accept-new' \
                          nixos-rebuild switch --flake "$flake#server" \
                          --target-host server@${osConfig.homelab.wireguard.serverAddress} \
                          --build-host server@${osConfig.homelab.wireguard.serverAddress} \
                          --elevate=sudo --ask-elevate-password
                      ;;
                  mac-mini)
                      NIX_SSHOPTS='-o StrictHostKeyChecking=accept-new' \
                          nixos-rebuild switch --flake "$flake#mac-mini" \
                          --target-host server@${osConfig.homelab.wireguard.macMiniAddress} \
                          --build-host server@${osConfig.homelab.wireguard.macMiniAddress} --sudo
                      ;;
                  laptop)
                      nixos-rebuild switch --flake "$flake#laptop" --sudo
                      ;;
                  *)
                      echo "usage: switch <server|mac-mini|laptop>" >&2
                      return 1
                      ;;
              esac
          }
          complete -W "server mac-mini laptop" switch
        '';
    };

    programs.plasma = {
        enable = true;

        input.touchpads = [
            {
                name = "SYNA32EB:00 06CB:CEE7 Touchpad";
                vendorId = "06cb";
                productId = "cee7";
                disableWhileTyping = false;
            }
        ];

        panels = [
            {
                location = "bottom";
                height = 44;
                widgets = [
                    "org.kde.plasma.kickoff"
                    "org.kde.plasma.pager"
                    {
                        iconTasks.launchers = [
                            "applications:org.kde.dolphin.desktop"
                            "applications:firefox.desktop"
                            "applications:spotify.desktop"
                            "applications:org.kde.konsole.desktop"
                        ];
                    }
                    "org.kde.plasma.marginsseparator"
                    "org.kde.plasma.systemtray"
                    "org.kde.plasma.digitalclock"
                    "org.kde.plasma.showdesktop"
                ];
            }
        ];
    };
}
