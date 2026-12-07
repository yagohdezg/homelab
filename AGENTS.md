# AGENTS.md

NixOS flake (`nixos-unstable`) for `server` (x86_64), `mac-mini` (aarch64), `local` (WSL), and `laptop` (x86_64, hostname `pc`). Shared values in `config.nix`, private config & `sops-nix` secrets in the `private` flake input (`yagohdezg/homelab-secrets`), services in `modules/`.

## Hard approval gates

Always get explicit user approval in the current conversation before:
1. **Secrets:** reading, decrypting, or exposing any sops secret (`sops -d/edit/set`, `/run/secrets/**`, `EnvironmentFile`, `podman exec ... env`, private keys). Reading encrypted `secrets.yaml` key names and `.sops.yaml` is fine.
2. **Deploys:** activating or changing any host's running state (`switch`, `nixos-rebuild switch/boot/test/dry-activate`, restarting sops-backed units). Read-only checks (`nix eval`, `nix flake check`, `nixos-rebuild dry-build`, logs/status) are fine.

## Rules

- **Public repo:** never commit secrets, personal domains/emails, private IPs, tracker names, or unfixed vulnerability details here — put private config/secrets in `yagohdezg/homelab-secrets` and keep security-sensitive issues in that private repo.
- After every successful deploy (`switch` + verification checks), commit and push to `main` (pull/rebase first if behind).
- Track backlog, upgrades, and security tasks in GitHub Issues (`gh issue`), not `.md` files.
- Do not write comments in `.nix` files.
- Never bump `stateVersion`.
- Never hardcode secrets; use `sops.templates` and `config.sops.placeholder.*`.
- `sudo -u svc-<stack>` fails from `/home/<user>` (`0700`); always `cd /tmp` first. Hosts have no passwordless root `sudo`.
- `mac-mini`: never touch EFI variables (`canTouchEfiVariables = false`, `systemd-boot.graceful = true`, `extractPeripheralFirmware = false`). Prefer `--build-host server@...` for heavy builds.
