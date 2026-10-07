# Homelab Architecture

> Orientation doc for agents and humans. Read this before digging through the
> flake. It explains what exists, where it lives, how the pieces fit, and the
> invariants that are easy to break.
>
> Branch context: work happens on `feature/public` (secrets variabilized,
> public-release hardening). See `SECURITY.md` for the current security
> backlog — this doc is descriptive, not a replacement.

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
  `modules/{storage,wireguard,mullvad,nextcloud,finance,mediaserver,observability,home-assistant,immich,open-webui,librechat,codeinterpreter,vert,cv,users}.nix`.
  (`modules/minecraft.nix` is parked: no host imports it.)
- **`mac-mini`**: `config.nix`, `homelab/mac-mini/{configuration,hardware-configuration}.nix`,
  `modules/{site,pihole}.nix`, plus `nixos-apple-silicon` support (`modules/llm.nix`
  is parked: no host imports it).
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
  pihole.nix                   # Pi-hole FTL DNS + dashboard for the WireGuard subnet (mac-mini)
  nextcloud.nix                # nextcloud + mariadb + redis + onlyoffice + restic backup
  finance.nix                  # "Sure" Rails app + postgres + redis + sidekiq
  mediaserver.nix              # *arr stack pod, jellyfin, qbittorrent (VPN-bound)
  observability.nix            # prometheus + grafana + node/nut/podman exporters
  home-assistant.nix           # home-assistant + frigate + mosquitto
  open-webui.nix               # Open WebUI + LiteLLM + SearXNG + Open Terminal (server)
  librechat.nix                # LibreChat + MongoDB + ClickHouse admin panel (server);
                               # libre.<dns> and admin.libre.<dns> point here
  codeinterpreter.nix          # Code Interpreter API for LibreChat (server); internal
                               # "ai" network only, no published port
  vert.nix                     # VERT file-conversion UI + vertd (server); builds
                               # upstream's Containerfile from upstream main
  cv.nix                       # Reactive Resume + postgres (server); cv.<dns>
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
config/                        # app configs: prometheus.yml, frigate.yml, mosquitto.conf,
                               # cross-seed.js, qbit-manage.yml, configarr*.yml,
                               # grafana/ (provisioning + dashboards)
scripts/                       # dns_update.py, mullvad-conf.sh (sops-templated)
```

---

## 4. Central config: `config.nix`

Public-safe constants only, exposed as `config.homelab.<key>` in every module.
Modules read from here rather than hardcoding; when adding a tunable, add it
here and reference `config.homelab...`.

Key values: `user=server`, `userUid=1000`, `aiUser=ai`, `aiUid=1001`, `timezone`, `dns=example.com`,
`acmeEmail`, `hosts.{mac-mini,camera}.ip`, `wireguard.{subnet,macMiniIp,macMiniAddress,serverAddress,peers}`,
`paths.data.{cold,hot}`, `paths.{logs,cache,config}`,
`services.{prometheus,nginx,mullvad,pihole,llm,minecraft,openWebui,observability,dnsUpdate}`.

**Secrets never go here.** Secrets go in `secrets.yaml` and reach modules via
`sops.secrets` / `sops.templates` (section 6).

---

## 5. Containers: rootless Podman + quadlet

- `virtualisation.podman` + `virtualisation.quadlet.enable` are set per host
  (server via `configuration.nix`, mac-mini via module, local via `wsl.nix`).
- All app containers are **rootless user units**, generated into a user scope
  (not system scope). **This is required** — a plain rootless container without
  a resolvable user scope cannot reference e.g. `nextcloud.network`.
  - Every container runs as the **service user of its trust domain**, from
    `config.homelab.stacks` (`modules/users.nix`): `svc-media` 1100, `svc-cloud`
    1101, `svc-photos` 1102, `svc-finance` 1103, `svc-obs` 1104, `svc-home`
    1105, `svc-vert` 1106, and `ai` 1001. Rootless podman maps container root to
    the host user running podman, so a container escape lands in that domain
    only, and each domain owns its data directories (`0750`). `server` (uid
    1000) is an interactive admin and runs no containers.
  - Each domain has its own podman storage and a non-overlapping subid range
    (`config.homelab.stacks`), because two users cannot share a `graphroot` and
    auto-assignment would hand every user the same range.
- `modules/storage.nix` creates the podman roots and pins each user's overlay
  `graphroot` to `<home>/containers` via `~/.config/containers/storage.conf`.
  The store lives inside the user's home (podman's default rootless layout), so
  there is no shared store root and no extra directory per user to place.
- **Pods**: the media stack (`mediaserver.nix`) shares a pod with
  `UserNS=keep-id`, so the container user maps to the stack user (`svc-media`)
  and bind mounts match.
  qbittorrent is deliberately *outside* the pod on host network, sharing the
  host's Mullvad routing. Leak protection comes from **Mullvad lockdown-mode**
  (enabled in `scripts/mullvad-conf.sh`), which blocks all non-tunnel traffic
  while disconnected.
### Service users (one per trust domain)

Since 2026-10-02 each trust domain runs its own unprivileged system user, and `server` is an
admin that runs no containers. `config.homelab.stacks` + `modules/users.nix` are the single
source of truth.

| domain | user | uid | gid | subid range | podman exporter |
|---|---|---|---|---|---|
| AI | `ai` | 1001 | 986 | 200000-265535 | 9882 |
| media | `svc-media` | 1100 | 981 | 300000-365535 | 9883 |
| cloud | `svc-cloud` | 1101 | 984 | 400000-465535 | 9884 |
| photos | `svc-photos` | 1102 | 979 | 500000-565535 | 9885 |
| finance | `svc-finance` | 1103 | 983 | 600000-665535 | 9886 |
| observability | `svc-obs` | 1104 | 980 | 700000-765535 | 9887 |
| home | `svc-home` | 1105 | 982 | 800000-865535 | 9888 |
| vert | `svc-vert` | 1106 | 978 | 900000-965535 | 9889 |
| cv | `svc-cv` | 1107 | auto | 1000000-1065535 | 9890 |

- The `gid` column is what NixOS happens to have picked; only the uids are pinned. A new
  domain's gid is allocated on first activation and persisted in `/var/lib/nixos/gid-map`, so
  adding one does not move the gids already in use.
- Every user has `linger` (their systemd user manager runs at boot), their own podman storage
  (`<home>/containers`) and their own subid range; quadlet-nix puts
  `ConditionUser=<uid>` on each unit, so a unit only runs in its owner's manager.
- `server` has `extraGroups = [ "wheel" ]` only, no `NOPASSWD`, and
  `nix.settings.trusted-users = [ "root" ]`. Deploys pass
  `--elevate=sudo --ask-elevate-password` so the remote sudo can prompt for a password.
- Inspecting another domain needs root: `sudo systemctl --user -M svc-media@ status jellyfin.service`
  (or `sudo -u svc-media XDG_RUNTIME_DIR=/run/user/1100 systemctl --user ...`). The journal is
  readable without root: `journalctl _SYSTEMD_USER_UNIT=jellyfin.service`.

**Four traps, all of which cost downtime during the migration:**

1. **uid != gid.** `users.groups.<name> = {}` lets NixOS assign the gids (978-984); the users got
   1100-1106. Anything that assumes `gid == uid` leaves the podman user without the group access it
   needs to `statfs`/`chown` its own bind-mount sources, and containers fail with
   `permission denied` *before* starting. Use the real gid.
2. **`keep-id` without a uid.** Plain `UserNS = "keep-id"` maps the *host* uid to the same value
   inside, so an image's user 1000 becomes a subuid (`<start>+999`) and stops owning the domain's
   data — containers that only read survive, ones that create files die. Use
   `keep-id:uid=1000,gid=1000` (media pod, qbittorrent) or the image's own user, as nextcloud does
   with `keep-id:uid=33,gid=33`.
3. **Stale ownership.** Files created while a mapping was wrong keep that uid forever. Any userns
   change needs one `chown -R <user>:<group>` pass over the domain's trees afterwards.
4. **Unit start must not equal an image pull.** A fresh user has an empty image store, and a
   failing pod member tears down the whole pod, killing the other members' in-flight pulls.
   Pre-pull as the domain user (`podman pull`) before starting a domain for the first time.

- **Ports**: each container's `PublishPort` is compensated by opening the host
  firewall port in the module (`networking.firewall.allowedTCPPorts`). If you
  add a published port, add the firewall entry in the same file.
- Secrets reach containers via `EnvironmentFile = [ config.sops.templates.X.path ]`
  or a read-only bind-mount of the rendered template volume.

---

## 6. Secrets (sops-nix)

- `secrets.yaml` is sops/age-encrypted; `.sops.yaml` lists recipients (local,
  server, mac-mini, plus a dead `rpi` entry that still needs removing — see
  `SECURITY.md` §6). Committing `secrets.yaml`/`.sops.yaml` is intended.
- Decryption uses each host's `/etc/ssh/ssh_host_ed25519_key` (set in
  `flake.nix` `sopsModule`).
- Two patterns:
  1. `sops.secrets."a/b" = {};` → raw secret file at `config.sops.secrets."a/b".path`.
  2. `sops.templates."x" = { content = builtins.replaceStrings [ "@placeholder@" ]
     [ config.sops.placeholder."a/b" ] (...); };` → rendered file at
     `config.sops.templates."x".path`, typically mode `0400`/`0600` owner `server`.
- Prefer templates + `EnvironmentFile`/volume mounts over `environment.etc`
  `.source = <plaintext file>`: the latter copies plaintext into the
  world-readable `/nix/store` (see `SECURITY.md` §6).
- `neededForUsers = true` is required on secrets used as `hashedPasswordFile`.

**Templated tracked files.** `config/frigate.yml`, `config/cross-seed.js`,
`config/mosquitto.conf`, `config/qbit-manage.yml` and `scripts/*.sh|py` hold
`@placeholder@` tokens only; the values come from `secrets.yaml` through
`sops.templates`. Add a new value by adding the key to `secrets.yaml` and a
token/placeholder pair to the module, never by pasting a value into the
tracked file.

Writing a template does not update anything that is already running: sops-nix
replaces the rendered file by rename, so a container keeps the file it mounted at
start. Add `restartUnits = [ "<unit>" ]` to the template so the change is applied
on the next switch. Units that quadlet-nix runs in a user manager (`svc-media`)
need a small system oneshot that calls `systemctl --user -M <user>@ try-restart
<unit>` — see `cross-seed-config-restart` in `modules/mediaserver.nix`.

---

## 7. Networking & ingress

Ingress terminates on **mac-mini**, not server:

- `modules/site.nix` (mac-mini) runs nginx with Let's Encrypt (ACME) and
  security headers, and proxies each `*.example.com` vhost to the server's
  WireGuard address `10.100.0.5` (e.g. `watch.*`→server:2000, `requests.*`→2002,
  `nextcloud.*`→3000, `ha.*`→5004, `office.*`→3001, `finance.*`→4000,
  `chat.*`→3010, `libre.*`→3013, `llm.*`→3011, `vert.*`→3012 with
  `/api/`→24153, `cv.*`→3014, `admin.libre.*`→3015). Those
  origin ports are firewall-scoped to the `wg-hub` interface, so they are not
  reachable from the LAN.
- **`dns-update`** (`scripts/dns_update.py`, sops-templated) polls the public
  IP and updates Cloudflare A records to point at the home WAN. It runs on
  mac-mini via `systemd.services.dns-update` and rewrites records when a site
  becomes unreachable.
- **WireGuard hub is mac-mini**: `wg0` on `10.100.0.1/24`, port 51820, clients
  `.2`–`.6` (listed in `config.homelab.wireguard.peers`), with NAT masquerade on
  `end0`. `server` joins as `wg-hub` on `10.100.0.5/32`. Service ingress (nginx
  upstreams, admin UIs) runs over this tunnel; clients reach services directly at
  `10.100.0.5:<port>`.
- **Pi-hole** (`pihole.nix`, mac-mini) is the resolver for the WireGuard subnet:
  it answers on `10.100.0.1:53` (wg0) and `127.0.0.1:53` (used by the `pihole`
  CLI) only. Peers point their resolver at `10.100.0.1`; LAN/WAN hosts cannot
  reach it. Dashboard: `http://10.100.0.1:3080/admin`. The firewall opens
  `53/tcp+udp` and `3080/tcp` on `wg0` only, and the dashboard/API has a
  webserver ACL for `10.100.0.0/24`.
- It runs on the hub and **not** on server deliberately. Server egresses through
  Mullvad, which rejects plain DNS on port 53 host-wide (`host example.com
  1.1.1.1` → "connection refused" while 443 works), so a public upstream there
  dies with "failed to send UDP request: Operation not permitted" and REFUSED
  answers. Pointing it at server's systemd-resolved stub instead would make
  WireGuard DNS depend on the VPN tunnel. mac-mini has a direct connection, and
  `pihole.nix` therefore uses public upstreams (`config.homelab.services.pihole.upstreams`).
- The listener is `listeningMode = "NONE"` plus
  `misc.dnsmasq_lines = [ "bind-dynamic" "interface=wg0" "listen-address=127.0.0.1" ]`.
  dnsmasq must bind specific addresses rather than the wildcard: a TCP wildcard
  bind on port 53 fails with "Address already in use" when another resolver
  already owns a specific address on that port (`SO_REUSEADDR` only rescues the
  UDP socket, so the symptom is a resolver that half-works), and `bind-dynamic`
  re-binds when the wg0 address is recreated, which `bind-interfaces` (Pi-hole's
  `BIND` mode) does not.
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
| librechat + mongo | server | 3013 | librechat.nix |
| librechat admin panel | server | 3015 | librechat.nix |
| code interpreter (codeapi) | server | internal | codeinterpreter.nix |
| litellm + postgres | server | 3011 | open-webui.nix |
| searxng (web search) | server | internal | open-webui.nix |
| open-terminal (sandbox) | server | internal | open-webui.nix |
| ai-redis (Open WebUI sessions/cache) | server | internal | open-webui.nix |
| jellyfin..cross-seed pod | server | 2000–2008 | mediaserver.nix |
| qbittorrent | server | 8080 | mediaserver.nix |
| home-assistant / frigate / mqtt | server | 5004 / 5001-5003 / 5005 | home-assistant.nix |
| vert (web UI) | server | 3012 | vert.nix |
| vertd (video conversion API) | server | 24153 | vert.nix |
| reactive-resume (cv) + postgres | server | 3014 | cv.nix |
| pi-hole FTL DNS | mac-mini | 53/tcp+udp (wg0) | pihole.nix |
| pi-hole dashboard/API | mac-mini | 3080 (wg0) | pihole.nix |
| grafana | server | 3030 (not 3000 — nextcloud) | observability.nix |
| prometheus | server | 9090 | observability.nix |
| node / nut / podman exporters | server (+9100 mac-mini) | 9100 / 9101 / 9882 | observability.nix |
| WireGuard | mac-mini | 51820/udp | mac-mini/configuration.nix |

Exposure: `mac-mini` globally opens only `22` (SSH), `80`/`443` (nginx) and
`51820/udp` (WireGuard). Pi-hole's `53` and `3080` bind only `wg0`/loopback, so
they are not globally open either. On `server`, every service port above is scoped to the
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
(substitutes `@macMiniHost@` and the scrape/evaluation intervals from
`config.homelab.services.prometheus`). Grafana (3030) reads Prometheus and gets
its admin password from a sops-rendered env file. Retention is
`homelab.services.observability.retention = 365d`.

---

## 10. Deployment

From the WSL `local` host (aliases in `local/wsl.nix`):

```bash
switch server     # nixos-rebuild switch --flake ~/git/homelab#server
                  # --build-host/--target-host server over the WireGuard tunnel,
                  # --elevate=sudo --ask-elevate-password
switch mac-mini   # same, targeting server@10.100.0.1 (the hub), with --sudo
switch local      # local activation on the WSL host
```

`README.md` documents the deploy and read-only check commands, plus two
recurring mac-mini issues: `nix flake update` can pin a too-new `nixos-apple-silicon` commit whose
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