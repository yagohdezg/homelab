# Homelab

A NixOS flake for four hosts: `server`, `mac-mini`, `local` (WSL), and `laptop`
(hostname `pc`). `docs/architecture.md` describes the wiring; `SECURITY.md` holds
the hardening backlog.

## Deploy

The `switch` shell function in `local/wsl.nix` and `laptop/home.nix` builds and
activates a host:

```bash
switch server     # nixos-rebuild switch --flake ~/git/homelab#server
switch mac-mini   # --build-host/--target-host over the WireGuard tunnel
switch local
switch laptop
```

Read-only checks, no activation:

```bash
nix flake check
nixos-rebuild build --flake .#server
nixos-rebuild dry-build --flake .#server
```

## Other commands

```bash
# Hash a password for users.users.<name>.hashedPasswordFile (WSL login)
openssl passwd -6

# Refresh a host's hardware configuration
ssh server "nixos-generate-config --show-hardware-config" > homelab/server/hardware-configuration.nix
```

## OpenCode desktop (Windows + WSL)

The `local` host runs the OpenCode server as `opencode-server` on
`0.0.0.0:4096`, so the Windows desktop app can reach it at
`http://127.0.0.1:4096` through WSL's localhost forwarding. Use the IPv4
literal, not `localhost`: `localhost` may resolve to `::1`, which the WSL
relay does not forward. The server generates its password on first start and
keeps it in `~/.config/opencode/service-prod.json` (mode 0600). Binding to
`0.0.0.0` is required for the forwarding; with WSL mirrored networking the
port can also be reachable from the LAN, so keep that password enabled.

1. Start WSL. The service starts with the distro; `systemctl status
   opencode-server` should be active. To boot WSL without opening a terminal,
   run `wsl.exe -d NixOS --exec /run/current-system/sw/bin/true` (replace
   `NixOS` with the name from `wsl -l -v`).
2. Install the Windows desktop app from
   <https://opencode.ai/update/api/latest/desktop/opencode/opencode-desktop-win-x64.exe>.
3. In WSL, run `opencode pair` and paste the printed
   `http://127.0.0.1:4096/auth/connect/...` link into the app's server address
   field. The link is single-use and expires after five minutes. If the app
   asks for credentials instead, the username is `opencode` and
   `opencode service get password` prints the password.
4. If `127.0.0.1` does not reach WSL, use `http://<wsl-ip>:4096` with the
   address printed by `hostname -I`.

Projects live in the WSL filesystem: open them by Linux path (for example
`/home/azazel/git/homelab`), or under `/mnt/c/...` for Windows drives. The
desktop app does not see `C:\` paths directly.

Logs and restarts:

```bash
journalctl -u opencode-server -f
sudo systemctl restart opencode-server
```

## Updating

Running `nix flake update` can pin `nixos-apple-silicon` to a commit whose
`uboot-asahi`/`m1n1`/`linux-asahi` derivations aren't in the binary cache yet,
forcing a slow local build on the mac-mini (which is otherwise headless/low-power).

Root cause: upstream `nixos-apple-silicon`'s CI only pushes those packages to
`nixos-apple-silicon.cachix.org` on pushes to `main`/`release-25.11`, or on a
nightly `0 6 * * *` cron. If `flake.lock` picks up a commit from earlier the
same day, the cache simply hasn't caught up yet.

To avoid the cache miss:

- After `nix flake update`, check the age of the pinned `nixos-apple-silicon`
  commit (`nix flake metadata` or inspect `flake.lock`) — if it's from the last
  ~24h, consider waiting for the next nightly cachix run before rebuilding.
- Before rebuilding the mac-mini, verify the cache actually has the derivation,
  e.g. `nix path-info --store https://nixos-apple-silicon.cachix.org <drv>` or
  simply `nix build --dry-run` and look for `will be fetched` vs `will be built`
  on the affected packages.
- If a local build is unavoidable, prefer building on the more powerful
  `server` host and deploying with `--build-host server@... --target-host
  mac-mini@...` rather than building on the mac-mini itself.

### mac-mini: "Failed to create EFI Boot variable entry: Read-only file system"

`nixos-rebuild switch` on the mac-mini can fail during `bootctl ... update`
with this error even though `boot.loader.efi.canTouchEfiVariables = false` is
already set. Apple Silicon's m1n1/U-Boot only exposes a minimal, read-only EFI
variable store — `canTouchEfiVariables = false` adds `--no-variables` to the
main `bootctl install/update` call, but bootctl still performs other EFI
variable writes (e.g. random-seed bookkeeping) that aren't covered by that
flag, so it hard-fails there instead of skipping gracefully.

Fix: set `boot.loader.systemd-boot.graceful = true;` (see
`homelab/mac-mini/configuration.nix`), which makes bootctl ignore EFI
variable write failures instead of aborting the switch.