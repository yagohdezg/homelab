# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, opencode, and similar) working in
this repository.

## What this repo is

A NixOS flake (`nixos-unstable`) for four hosts: `server` (x86_64), `mac-mini`
(aarch64 / Apple Silicon), `local` (WSL), and `laptop` (x86_64, hostname `pc`).
Shared values live in `config.nix`, host configs in `homelab/<host>/`, `local/`,
and `laptop/`, service modules in `modules/`, and secrets are managed by
**sops-nix** from `secrets.yaml` (and `laptop/secrets.yaml` for the laptop,
recipients in `.sops.yaml`). Background: `docs/architecture.md`, security backlog:
`SECURITY.md`, operational commands and known issues: `README.md`.

## Two hard approval gates

**Always ask the user before:**

1. **reading, decrypting, or otherwise exposing any sops secret**, and
2. **deploying** (changing the running state of any host).

These two actions are never taken on your own initiative. There is no
self-approval, no "the task obviously implies it", and no silent shortcut. Only an
explicit confirmation from the human user in the current conversation clears a gate.

## Gate 1 — sops secrets

Get explicit user approval before any action that produces or moves plaintext
secret material. Non-exhaustive list:

- Any `sops` decryption path: `sops -d`, `sops decrypt`, `sops secrets.yaml`,
  `sops edit`, `sops exec-env`, `sops exec-file`, `sops set`, `sops updatekeys`,
  or `sops` inside `nix-shell -p sops`, scripts, or pipelines.
- Anything that needs the age identity: `SOPS_AGE_KEY`, `sops.age.keyFile` paths,
  `ssh-to-age -private-key`, reading `~/.config/sops/age/keys.txt` or
  `~/.ssh/id_ed25519`.
- Reading rendered secrets on any host: `/run/secrets/**`, `/run/secrets.d/**`,
  `config.sops.templates.*.path` targets, `EnvironmentFile` contents,
  `systemctl show -p Environment`, `podman exec ... env`, or journal output that
  echoes a secret.
- Copying secret material anywhere: files, git, shell history, logs, temp files,
  or a third-party service/model prompt.

Allowed without approval: reading the encrypted `secrets.yaml` to see key names and
ciphertext, reading `.sops.yaml` for recipients, and inspecting `modules/*.nix` to
learn which `sops.secrets` / `sops.templates` names exist. Never copy a decrypted
value out of a secret file, and never write one into the repo.

## Gate 2 — deploys

Get explicit user approval before any action that builds-and-activates or otherwise
changes a host's running configuration, including:

- The `switch <server|mac-mini|local|laptop>` shell functions in `local/wsl.nix`
  and `laptop/home.nix`, the equivalent commands in `docs/architecture.md` and
  `README.md`, and any raw `nixos-rebuild switch --flake ... --build-host ... --target-host ...` form.
- Any `nixos-rebuild` activation verb: `switch`, `boot`, `test`, `dry-activate`,
  with or without `--flake`, `--target-host`, `--build-host`, or `--sudo`.
- Equivalent indirect routes: running `nixos-rebuild` over SSH on a host, hand-rolling
  activation with `nix-env`/`systemctl`, other deploy tools (`colmena`, `deploy-rs`),
  or restarting units whose environment is rendered from sops templates.
- Any local (`local` / WSL or `laptop`) switch, even though it is the dev machine.

Read-only evaluation is fine without approval: `nix flake check`, `nix eval`,
`nixos-rebuild build`, `nixos-rebuild dry-build`, `nix build --dry-run`, and reading
files. Say so when you are doing a read-only check instead of a deploy.

## Prompt protocol

Before crossing either gate:

1. Stop. Do not run the command, and do not queue it "for later in the same step".
2. State the gate (secret read or deploy), the exact command, and the target host.
   For a secret, also state which secret/key names are involved and what it reveals.
   For a deploy, also state what changes and which host reboots or restarts.
3. Wait for an explicit "yes" from the user. Silence, a previous approval, an
   unrelated "continue", or your own reasoning is not approval.
4. Approvals are per-action and per-target. If the command, host, or scope changes,
   ask again.
5. After the action, report what happened. If secret material was printed, say so and
   recommend rotating or unsetting it; never save it to disk.

If the user asks for the value of a secret, ask for approval first, and offer a
non-secret alternative (for example changing a `config.homelab.*` value, adding a
`sops.secrets` entry, or using `config.sops.placeholder.*`).

## Command recommendations

When handing the user commands to run on a host, account for these:

- Hosts have **no passwordless root sudo** — `sudo -n -l` itself prompts. Never
  ask for the password; print a copy-paste block instead. On `server`, NOPASSWD is
  scoped with `runAs` to the stack users (`homelab/server/configuration.nix`), so
  `sudo -u svc-<stack> ...` runs unprompted while `sudo <anything as root>` still
  asks.
- `sudo -u svc-<stack>` (or `sudo -u ai`) **fails from a home directory**:
  `/home/<user>` is `0700` and stack users are in their own group only, so sudo
  dies with `cannot chdir to /home/<user>: Permission denied` before running
  anything. Start such blocks with `cd /tmp` and use absolute paths in redirects
  (the redirect runs in the invoking shell, not the container).
- `server` has no SSH alias pointing at itself. If the session is already on that
  host, omit the `ssh server` step — otherwise it fails to resolve.

## Standing repo rules

- Do not commit or push unless the user asks. `local/`, `config/*`, and `scripts/*`
  contain deployment-sensitive material.
- Keep secrets out of `config.nix`, `environment.etc` sources, and unit
  `Exec`/`Environment` literals; use `sops.templates` and
  `config.sops.placeholder.*` instead.
- `stateVersion` is fixed per host. Never bump it.
- New service: `modules/<name>.nix`, add it to the host's module list in `flake.nix`,
  open the firewall port in the module, add a `modules/site.nix` entry if it needs
  external TLS.
- Set `uid = config.homelab.userUid` (or `aiUid` for the AI stack) on every quadlet
  container, pod, and network.
- mac-mini must never touch EFI variables (`canTouchEfiVariables = false`,
  `systemd-boot.graceful = true`, `hardware.asahi.extractPeripheralFirmware = false`).
- Prefer `--build-host server@...` for heavy builds; the mac-mini is headless and
  low-power.
- Do not write comments that restate the code; comment only non-obvious constraints.
