# Homelab Architecture

> Orientation doc for agents and humans. Read this before digging through the
> flake. It explains what exists, where it lives, how the pieces fit, and the
> invariants that are easy to break.
>
> Branch context: work happens on `feature/public` (secrets variabilized,
> public-release hardening). See `AUDIT.md` and `SECURITY_WORKPLAN.md` for the
> current security backlog — this doc is descriptive, not a replacement.

---

## 1. What this is

A single NixOS flake that declaratively manages three machines:

| Host key  | Arch          | Role | Physical / runtime |
|-----------|---------------|------|--------------------|
| `server`  | `x86_64-linux`| App + media + data host | Bare-metal Intel box, `192.0.2.2` |
| `mac-mini`| `aarch64-linux`| Edge gateway: nginx/TLS, WireGuard, DNS updater, LLM | Apple Silicon, `192.0.2.1`, headless |
| `local`   | `x86_64-linux`| Developer workstation | WSL2 + NVIDIA, uses `bootstrap`/`home-manager` |

Everything is rootless **Podman** driven by **quadlet** (systemd-generated
units), with secrets from **sops-nix**. There is no Docker, no Kubernetes, no
Ansible. If you change a service, you change a Nix module and rebuild.

---

## 2. Entry point & composition

`flake.nix` is the only entry point. It declares inputs (nixpkgs-unstable,
sops-nix, nixos-apple-silicon, NixOS-WSL, home-manager, nixos-vscode-server,
quadlet-nix) and builds `nixosConfigurations.{server,mac-mini,local}`.

Modules are composed per host. **A module is only active on a host if that
host's list imports it** — grep `flake.nix` first when looking for a service.

- **`server`**: `config.nix`, `homelab/server/{configuration,hardware-configuration,drives,ups}.nix`,
  `modules/{storage,mullvad,nextcloud,finance,mediaserver,observability,home-assistant,immich,open-webui,vert}.nix`.
  (`modules/minecraft.nix` exists but its import is commented out.)
- **`mac-mini`**: `config.nix`, `homelab/mac-mini/{configuration,hardware-configuration}.nix`,
  `modules/{site,llm}.nix`, plus `nixos-apple-silicon` support.
- **`local`**: `config.nix`, `local/wsl.nix` (+ `local/nvidia.nix`), WSL/home-manager/vscode-server modules.

Shared sops defaults live in the `sopsModule` `let`-binding in `flake.nix`
(`secrets.yaml`, YAML, age key = host SSH ed25519 key).

---

## 3. File map

```
flake.nix                      # inputs + nixosConfigurations (host composition)
config.nix                     # central, public-safe homelab.* values (NOT secrets)
secrets.yaml                   # sops-encrypted values (safe to commit, encrypted)
.sops.yaml                     # age recipients / creation rules

modules/                       # reusable NixOS modules (see host import lists)
  site.nix                     # nginx vhosts + ACME + Cloudflare DNS-update service (mac-mini)
  storage.nix                  # podman dirs / storage.conf graphroot (rootless store)
  mullvad.nix                  # Mullvad VPN daemon + auto-login
  nextcloud.nix                # nextcloud + mariadb + redis + onlyoffice + restic backup
  finance.nix                  # "Sure" Rails app + postgres + redis + sidekiq
  mediaserver.nix              # *arr stack pod, jellyfin, qbittorrent (VPN-bound)
  observability.nix            # prometheus + grafana + node/nut/podman exporters
  home-assistant.nix           # home-assistant + frigate + mosquitto
  open-webui.nix               # Open WebUI + LiteLLM + SearXNG + Open Terminal (server)
  vert.nix                     # VERT file-conversion UI + vertd (server); builds
                               # upstream's Containerfile from upstream main
  llm.nix                      # llama.cpp llama-server (mac-mini)
  minecraft.nix                # NeoForge server (currently NOT imported)

homelab/
  server/  configuration.nix   # boot, users, ssh, fail2ban, nix, intel GPU/transcode
           drives.nix          # disk1/disk2 + mergerfs /storage pool
           ups.nix             # NUT (Eaton Ellipse ECO)
           hardware-configuration.nix
  mac-mini/configuration.nix   # bootctl/graceful, WireGuard wg0 hub, ssh, node_exporter
            hardware-configuration.nix

local/
  wsl.nix                      # WSL host, user azazel, home-manager, deploy aliases
  nvidia.nix                   # NVIDIA driver/CUDA

lib/podman-exporter.nix        # buildGoModule: prometheus-podman-exporter 1.19.0
images/qbittorrent.Dockerfile  # qbittorrent-nox + VueTorrent, built by podman
config/                        # app configs: prometheus.yml, frigate.yml, mosquitto.conf, cross-seed.js
scripts/                       # dns_update.py, mullvad-conf.sh (sops-templated)
```

---

## 4. Central config: `config.nix`

Public-safe constants only, exposed as `config.homelab.<key>` in every module.
Modules read from here rather than hardcoding; when adding a tunable, add it
here and reference `config.homelab...`.

Key values: `user=server`, `userUid=1000`, `aiUser=ai`, `aiUid=1001`, `timezone`, `dns=example.com`,
`acmeEmail`, `hosts.{server,mac-mini,camera}.ip`, `wireguard.*`,
`paths.data.{cold,hot}`, `paths.{logs,cache,config,containers}`,
`services.{prometheus,mullvad,llm,observability,dnsUpdate}`.

**Secrets never go here.** Secrets go in `secrets.yaml` and reach modules via
`sops.secrets` / `sops.templates` (section 6).

---

## 5. Containers: rootless Podman + quadlet

- `virtualisation.podman` + `virtualisation.quadlet.enable` are set per host
  (server via `configuration.nix`, mac-mini via module, local via `wsl.nix`).
- All app containers are **rootless user units**, generated into a user scope
  (not system scope). **This is required** — a plain rootless container without
  a resolvable user scope cannot reference e.g. `nextcloud.network`.
  - Most services run as `uid = cfg.userUid` (`server`, uid 1000).
  - The **AI stack** (`open-webui`, `litellm`, `litellm-db`, `searxng`,
    `open-terminal`) runs as `uid = cfg.aiUid` (`ai`, uid 1001). Rootless podman
    maps container root to the host user running podman, so this confines a
    container escape to `ai` instead of the admin `server`.
- `modules/storage.nix` creates the podman roots as user-owned dirs and pins
  the overlay `graphroot` to `paths.containers` (`/var/lib/podman-images`) via
  `~/.config/containers/storage.conf`, keeping images off the root FS.
- **Pods**: the media stack (`mediaserver.nix`) shares a pod with
  `UserNS=keep-id`, so container uid 1000 == host `server` and bind mounts match.
  qbittorrent is deliberately *outside* the pod on host network, sharing the
  host's Mullvad routing. Leak protection comes from **Mullvad lockdown-mode**
  (enabled in `scripts/mullvad-conf.sh`), which blocks all non-tunnel traffic
  while disconnected.
- **Ports**: each container's `PublishPort` is compensated by opening the host
  firewall port in the module (`networking.firewall.allowedTCPPorts`). If you
  add a published port, add the firewall entry in the same file.
- Secrets reach containers via `EnvironmentFile = [ config.sops.templates.X.path ]`
  or a read-only bind-mount of the rendered template volume.

---

## 6. Secrets (sops-nix)

- `secrets.yaml` is sops/age-encrypted; `.sops.yaml` lists recipients (local,
  server, rpi, mac-mini). Committing `secrets.yaml`/`.sops.yaml` is intended.
- Decryption uses each host's `/etc/ssh/ssh_host_ed25519_key` (set in
  `flake.nix` `sopsModule`).
- Two patterns:
  1. `sops.secrets."a/b" = {};` → raw secret file at `config.sops.secrets."a/b".path`.
  2. `sops.templates."x" = { content = builtins.replaceStrings [ "@placeholder@" ]
     [ config.sops.placeholder."a/b" ] (...); };` → rendered file at
     `config.sops.templates."x".path`, typically mode `0400`/`0600` owner `server`.
- Prefer templates + `EnvironmentFile`/volume mounts over `environment.etc`
  `.source = <plaintext file>`: the latter copies plaintext into the
  world-readable `/nix/store` (see `AUDIT.md` #2).
- `neededForUsers = true` is required on secrets used as `hashedPasswordFile`.

**Sensitive tracked files to be careful with** (currently committed, pending
sops migration per `AUDIT.md`): `config/frigate.yml`, `config/cross-seed.js`,
`config/mosquitto.conf`, `scripts/mullvad-conf.sh`. Treat any credentials in
these as compromised; do not surface them, and do not expand their use.

---

## 7. Networking & ingress

Ingress terminates on **mac-mini**, not server:

- `modules/site.nix` (mac-mini) runs nginx with Let's Encrypt (ACME) and
  security headers, and proxies each `*.example.com` vhost to the server's
  WireGuard address `10.100.0.5` (e.g. `watch.*`→server:2000, `requests.*`→2002,
  `nextcloud.*`→3000, `ha.*`→5004, `office.*`→3001, `finance.*`→4000,
  `chat.*`→3010, `llm.*`→3011, `vert.*`→3012 with `/api/`→24153). Those
  origin ports are firewall-scoped to the `wg-hub` interface, so they are not
  reachable from the LAN.
- **`dns-update`** (`scripts/dns_update.py`, sops-templated) polls the public
  IP and updates Cloudflare A records to point at the home WAN. It runs on
  mac-mini via `systemd.services.dns-update` and rewrites records when a site
  becomes unreachable.
- **WireGuard hub is mac-mini**: `wg0` on `10.100.0.1/24`, port 51820, clients
  `.2`–`.4`, with NAT masquerade on `end0`. `server` joins as `wg-hub` on
  `10.100.0.5/32`. Service ingress (nginx upstreams, admin UIs) runs over this
  tunnel; clients reach services directly at `10.100.0.5:<port>`.
- **server** runs the `mullvad-vpn` module: `services.mullvad-vpn` +
  auto-login/connect, Mullvad DNS, DoT DNSSEC via `systemd-resolved`, and
  `checkReversePath = "loose"` for the VPN interface. qbittorrent binds it.

---

## 8. Services, ports & data

| Service | Host | Host port(s) | Module |
|---|---|---|---|
| nginx / ACME | mac-mini | 80, 443 | site.nix |
| llama-server (llama.cpp) | mac-mini | 8090 | llm.nix |
| nextcloud | server | 3000 | nextcloud.nix |
| onlyoffice | server | 3001 | nextcloud.nix |
| finance (Sure) web / db | server | 4000 / 4001 | finance.nix |
| open-webui | server | 3010 | open-webui.nix |
| litellm + postgres | server | 3011 | open-webui.nix |
| searxng (web search) | server | internal | open-webui.nix |
| open-terminal (sandbox) | server | internal | open-webui.nix |
| ai-redis (Open WebUI sessions/cache) | server | internal | open-webui.nix |
| jellyfin..cross-seed pod | server | 2000–2008 | mediaserver.nix |
| qbittorrent | server | 8080 | mediaserver.nix |
| home-assistant / frigate / mqtt | server | 5004 / 5001-5003 / 5005 | home-assistant.nix |
| vert (web UI) | server | 3012 | vert.nix |
| vertd (video conversion API) | server | 24153 | vert.nix |
| grafana | server | 3030 (not 3000 — nextcloud) | observability.nix |
| prometheus | server | 9090 | observability.nix |
| node / nut / podman exporters | server (+9100 mac-mini) | 9100 / 9101 / 9882 | observability.nix |
| WireGuard | mac-mini | 51820/udp | mac-mini/configuration.nix |

Exposure: `mac-mini` globally opens only `22` (SSH), `80`/`443` (nginx) and
`51820/udp` (WireGuard). On `server`, every service port above is scoped to the
`wg-hub` interface (reachable only by WireGuard peers / nginx) except SSH `22`
and MQTT `5005` (LAN IoT devices). Prometheus and all exporters bind
`127.0.0.1`; `mac-mini:9100` is allowed only on `wg0` and scraped at `10.100.0.1`.

**Storage** (`server`): `/storage` is a **mergerfs** pool over
`/mnt/disks/disk1` + `disk2` = `paths.data.cold` (media, nextcloud data).
`paths.data.hot = /var/lib/podman/data` holds DBs/app state. Config/cache/logs
live under `/var/lib/podman/config`, `/var/cache/podman`, `/var/log/podman`.
`drives.nix` defines the mounts + smartd; `ups.nix` runs NUT for the Eaton UPS.

**Backups**: `nextcloud.nix` defines a `services.restic.backups.nextcloud`
job (rclone remote `gdrive-nextcloud`, daily persistent timer).

---

## 9. Observability

Prometheus on server scrapes: itself, server node_exporter (9100), NUT via
`/ups_metrics` (9101), podman exporter (9882), and mac-mini node_exporter
(9100). Config is rendered from `config/prometheus.yml` via `pkgs.replaceVars`
(substitutes `@macMiniHost@`). Grafana (3030) reads Prometheus and gets its
admin password from a sops-rendered env file. Retention is
`homelab.services.observability.retention = 365d`.

---

## 10. Deployment

From the WSL `local` host (aliases in `local/wsl.nix`):

```bash
switch_server   # nixos-rebuild switch --flake .#server --target-host server@192.0.2.2 --sudo
switch_mac      # --flake .#mac-mini --target-host server@10.100.0.1 (WireGuard) --sudo
```

`README.md` also documents remote-build variants and two recurring mac-mini
issues: `nix flake update` can pin a too-new `nixos-apple-silicon` commit whose
Asahi packages aren't in cachix yet (slow local kernel build), and bootctl
fails on the read-only EFI var store unless
`boot.loader.systemd-boot.graceful = true` (already set).

---

## 11. Conventions & gotchas

- **Add a service**: create `modules/<name>.nix`, add it to the right host's
  `modules` list in `flake.nix`, open its firewall port in the module, add a
  nav/site entry in `modules/site.nix` if it needs external TLS.
- **`uid = config.homelab.userUid`** (or `aiUid` for the AI stack) on every
  quadlet container/pod/network — without it the unit lands in the wrong scope.
- **Keep secrets out of `config.nix`, `environment.etc` sources, and unit
  `Exec`/`Environment` literals.** Use sops templates.
- **systemd-boot/EFI**: mac-mini must never touch EFI vars (`canTouchEfiVariables
  = false`, `graceful = true`, `hardware.asahi.extractPeripheralFirmware = false`).
- **Intel transcode (server)**: `xe` is blacklisted in favor of `i915`; VAAPI
  uses `intel-media-driver` (`LIBVA_DRIVER_NAME=iHD`). Jellyfin/Frigate mount
  `/dev/dri`.
- Modules are declarative Nix — no shell provisioning, no imperative state
  outside sops/nix store. `stateVersion` is fixed per host; never bump it.
- Do not commit changes unless asked. `local/`, `config/*` and `scripts/*`
  contain deployment-sensitive material.