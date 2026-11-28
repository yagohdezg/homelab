# Canonical MCP server list, shared by OpenCode and Claude Code.
#
# Two scopes:
#
#   global  -> rendered into both clients' user configs, available everywhere
#   project -> written only into a project's own client config (see
#              `projectServers` in default.nix), so the server is reachable
#              only from inside that directory tree
#
# Two shapes per server:
#
#   url     -> remote HTTP server
#   command -> local stdio server, argv list, run as-is
#
# Tokens are read at run time by the wrappers below. OpenCode's `{file:...}`
# interpolation has no Claude Code equivalent, and a literal token would end up
# in the Nix store, so both clients get the same wrapper instead.
{ pkgs, homeDirectory }:
let
    # Torrent stack. QBT_URL/QBT_API_KEY stay out of the store and out of the
    # project config; that file only points at this stable path.
    qbtMcp = pkgs.writeShellScript "qbt-mcp-homelab" ''
        set -eu
        export QBT_URL="http://10.100.0.5:8080"
        export QBT_API_KEY="$(cat ${homeDirectory}/.config/opencode/qbt-api-key)"
        exec ${homeDirectory}/.local/bin/qbt-mcp "$@"
    '';
in {
    global = {
        cv = {
            url = "https://cv.example.com/mcp";
        };

        playwright = {
            command = [
                "${pkgs.nodejs}/bin/npx" "-y" "@playwright/mcp@latest"
                "--headless" "--browser" "chromium" "--isolated"
                "--executable-path" "${homeDirectory}/.nix-profile/bin/chromium"
                "--viewport-size" "1280x800"
                "--output-dir" "/tmp/opencode/playwright"
            ];
        };
    };

    project = {
        qbittorrent = {
            command = [ "${homeDirectory}/.local/bin/qbt-mcp-homelab" ];
        };

        mathsupport = {
            command = [ "${homeDirectory}/git/mathsupport/scripts/mcp.sh" ];
        };
    };

    # Installed by default.nix so project configs can name a path that survives
    # rebuilds instead of pinning a Nix store hash.
    files.".local/bin/qbt-mcp-homelab".source = qbtMcp;
}
