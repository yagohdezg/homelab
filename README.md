# Homelab

A NixOS flake for three hosts: `server`, `mac-mini`, and `local` (WSL).
`docs/architecture.md` describes the wiring; `SECURITY.md` holds the hardening
backlog.

## Deploy

The `switch` shell function in `local/wsl.nix` builds and activates a host:

```bash
switch server     # nixos-rebuild switch --flake ~/git/homelab#server
switch mac-mini   # --build-host/--target-host over the WireGuard tunnel
switch local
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