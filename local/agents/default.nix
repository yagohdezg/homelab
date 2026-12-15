{ config, lib, pkgs, osConfig, skillSources, ... }:
let
    homeDirectory = config.home.homeDirectory;
    mcp = import ./mcp.nix {
        inherit pkgs homeDirectory;
        dns = osConfig.homelab.dns;
        serverAddress = osConfig.homelab.wireguard.serverAddress;
    };

    toOpencode = server:
        if server ? url
        then { type = "remote"; inherit (server) url; }
        else { type = "local"; inherit (server) command; };

    toClaude = server:
        if server ? url
        then { type = "http"; inherit (server) url; }
        else {
            type = "stdio";
            command = builtins.head server.command;
            args = builtins.tail server.command;
        };

    toAgy = server:
        if server ? url
        then { inherit (server) url; }
        else {
            command = builtins.head server.command;
            args = builtins.tail server.command;
        };

    opencodeConfig = {
        "$schema" = "https://opencode.ai/config.json";
        model = "openrouter/deepseek/deepseek-v4.1-flash-1017";
        policies = [
            { action = "provider.use"; resource = "*"; effect = "deny"; }
            { action = "provider.use"; resource = "openrouter"; effect = "allow"; }
        ];
        commands = {
            goal = {
                description = "Set a session-scoped goal and auto-continue until complete.";
                template = "$ARGUMENTS";
                agent = "build";
            };
        };
        mcp.servers = lib.mapAttrs (_: toOpencode) mcp.global;
    };

    claudeMcp = {
        mcpServers = lib.mapAttrs (_: toClaude) mcp.global;
    };

    agyMcp = {
        mcpServers = lib.mapAttrs (_: toAgy) mcp.global;
    };

    projectServers = {
        "${homeDirectory}/git/homelab" = [ "qbittorrent" ];
        "/mnt/c/Users/yagohdezg/Nextcloud/Documents/study/uni" = [ "mathsupport" ];
    };

    projectFiles = lib.mapAttrsToList (dir: names:
        let servers = lib.genAttrs names (name: mcp.project.${name}); in {
            inherit dir;
            opencode = (pkgs.formats.json { }).generate "opencode-project.json" {
                "$schema" = "https://opencode.ai/config.json";
                mcp.servers = lib.mapAttrs (_: toOpencode) servers;
            };
            claude = (pkgs.formats.json { }).generate "claude-mcp-project.json" {
                mcpServers = lib.mapAttrs (_: toClaude) servers;
            };
        }) projectServers;

    opencodeFile = (pkgs.formats.json { }).generate "opencode.json" opencodeConfig;
    claudeMcpFile = (pkgs.formats.json { }).generate "claude-mcp.json" claudeMcp;
    agyMcpFile = (pkgs.formats.json { }).generate "agy-mcp-config.json" agyMcp;

    localSkills = lib.mapAttrs (name: _: ./skills + "/${name}")
        (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./skills));

    externalSkills = {
        rust-skills = skillSources.rust-skills;
    };

    skillLinks = lib.listToAttrs (lib.concatMap (prefix:
        lib.mapAttrsToList (name: source: lib.nameValuePair "${prefix}/${name}" {
            inherit source;
            recursive = true;
        }) localSkills
        ++ lib.mapAttrsToList (name: source: lib.nameValuePair "${prefix}/${name}" {
            inherit source;
        }) externalSkills
    ) [ ".agents/skills" ".config/opencode/skills" ".claude/skills" ".gemini/config/skills" ]);
in {
    home.file = skillLinks // mcp.files // {
        ".config/opencode/opencode.json".source = opencodeFile;
        ".gemini/config/mcp_config.json".source = agyMcpFile;
    };

    home.activation.claudeMcpServers =
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            target="$HOME/.claude.json"
            tmp="$(mktemp)"

            if [ ! -e "$target" ]; then
                printf '{}\n' > "$target"
            fi

            if ${pkgs.jq}/bin/jq --slurpfile new ${claudeMcpFile} '
                    . as $doc
                    | ($doc.homelabManagedMcpServers // []) as $previous
                    | ($new[0].mcpServers) as $servers
                    | $doc
                    | .mcpServers = (
                        (($doc.mcpServers // {})
                          | with_entries(select(.key as $k | ($previous | index($k)) | not)))
                        + $servers)
                    | .homelabManagedMcpServers = ($servers | keys)
                ' "$target" > "$tmp"; then
                if cmp -s "$tmp" "$target"; then
                    rm -f "$tmp"
                else
                    mv "$tmp" "$target"
                fi
            else
                rm -f "$tmp"
                echo "warning: could not merge MCP servers into $target" >&2
            fi
        '';

    home.activation.projectMcpServers =
        lib.hm.dag.entryAfter [ "writeBoundary" ] (''
            write_if_changed() {
                if [ -f "$2" ] && ${pkgs.diffutils}/bin/cmp -s "$1" "$2"; then
                    return 0
                fi
                ${pkgs.coreutils}/bin/install -D -m 644 "$1" "$2"
            }
        '' + lib.concatMapStrings (p: ''
            if [ -d ${lib.escapeShellArg p.dir} ]; then
                write_if_changed ${p.opencode} ${lib.escapeShellArg "${p.dir}/.opencode/opencode.json"}
                write_if_changed ${p.claude} ${lib.escapeShellArg "${p.dir}/.mcp.json"}
            else
                echo "project MCP: ${p.dir} not found, skipping" >&2
            fi
        '') projectFiles);
}
