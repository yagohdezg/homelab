# Shared agent config (OpenCode + Claude Code)

One definition per thing, rendered into both clients. Nothing is copied by hand
into `~/.config/opencode/` or `~/.claude/` any more.

## Layout

| Path | What it is |
| - | - |
| `mcp.nix` | The MCP server list. The only place a server is declared. |
| `skills/<name>/SKILL.md` | A skill, in the `SKILL.md` format both clients read. |
| `default.nix` | Home Manager module that renders the above. |

## Adding an MCP server

Add an entry to `mcp.nix` and switch. One of two shapes:

```nix
# remote HTTP
myserver = { url = "https://example.com/mcp"; };

# local stdio, argv list
myserver = { command = [ "npx" "-y" "@example/mcp-server" ]; };
```

Where it goes decides who sees it:

- `global` — both clients for every project: OpenCode from
  `~/.config/opencode/opencode.json`, Claude Code from `~/.claude.json` (user
  scope).
- `project` — only inside the directories listed in `projectServers`
  (`default.nix`). Activation writes `<dir>/.opencode/opencode.json` and
  `<dir>/.mcp.json`, which both clients merge on top of the global config.

Keep a server in `project` when it only makes sense for one tree: torrent
control (`qbittorrent`) is scoped to this repo, `mathsupport` to the uni
folder. `playwright` and `cv` stay global.

If the server needs a token, write a `writeShellScript` wrapper that `cat`s the
token file at run time and `exec`s the server, then point `command` at the
wrapper. Do not put the token in `mcp.nix`: a literal value would land in the
Nix store, and `{file:...}` is OpenCode-only. See `qbtMcp` in `mcp.nix`; it is
installed at `~/.local/bin/qbt-mcp-homelab` so the project config does not pin
a Nix store hash.

## Adding a skill

Create `skills/<name>/SKILL.md` with `name` and `description` frontmatter and
switch. It is linked into `~/.config/opencode/skills/<name>` and
`~/.claude/skills/<name>`; no registration list to update.

Frontmatter must stay within the intersection of the two formats. `name`,
`description`, `allowed-tools` and `license` are safe; Claude-specific keys
(`context`, `agent`, `disable-model-invocation`, ...) are ignored by OpenCode.

## Why the two mechanisms differ

- **OpenCode** reads MCP servers from `opencode.json`, which is generated whole
  and linked read-only from the store.
- **Claude Code** has no settings-file key for MCP servers. User-scope servers
  live in `~/.claude.json`, a file Claude Code writes itself (account details,
  trust decisions, per-project servers), so it cannot be linked from the store.
  Activation merges only the servers this module owns: the names from the last
  run are recorded in `homelabManagedMcpServers` and replaced, so removing an
  entry from `mcp.nix` also removes it from `~/.claude.json` on the next switch.
  Servers you add by hand with `claude mcp add` are left alone.

Project configs are generated files, not symlinks: `<project>/.opencode/opencode.json`
and `<project>/.mcp.json` are rewritten only when their content changes, and a
project whose directory is missing (the uni tree is only mounted on WSL) is
skipped with a note. Editing them by hand is pointless — the next switch
overwrites them.

`claude-code` itself comes from the `llm-agents` flake input (same source as
`droid`), which tracks upstream daily. It is added to `environment.systemPackages`
in `local/wsl.nix`.
