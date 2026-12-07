{ pkgs, homeDirectory, dns, serverAddress }:
let
    qbtMcp = pkgs.writeShellScript "qbt-mcp-homelab" ''
        set -eu
        export QBT_URL="http://${serverAddress}:8080"
        export QBT_API_KEY="$(cat ${homeDirectory}/.config/opencode/qbt-api-key)"
        exec ${homeDirectory}/.local/bin/qbt-mcp "$@"
    '';
in {
    global = {
        cv = {
            url = "https://cv.${dns}/mcp";
        };

        playwright = {
            command = [
                "${pkgs.nodejs}/bin/npx" "-y" "@playwright/mcp@latest"
                "--headless" "--browser" "chromium" "--isolated"
                "--executable-path" "${pkgs.chromium}/bin/chromium"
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

    files.".local/bin/qbt-mcp-homelab".source = qbtMcp;
}
