# nix-config

Multi-host NixOS flake (x86_64-linux only). Five hosts, one shared base:

| Host      | Role     | Machine                       | Notes                                  |
|-----------|----------|-------------------------------|----------------------------------------|
| `olympus` | `vps`    | headless VPS                  | server: nginx/SSO, nextcloud, stalwart, wg-easy (phones), wireguard hub |
| `hermes`  | `laptop` | Framework 16 (7040 AMD)       | desktop (sway), wireguard mesh + exit   |
| `hestia`  | `tower`  | Nvidia tower                  | desktop (sway), wireguard mesh + exit   |
| `hephaestus` | `implementer` | Fujitsu Esprimo P957 (i7-7700, 32 GB) | headless agents and cargo builds; wg-easy client, not a mesh node, no `id_priv` (`decisions/implementer-host.md`) |
| `vulcanus` | `implementer` | i7-10700, 64 GB | as `hephaestus`; both import `common/implementer.nix` |

Inputs track `nixpkgs-unstable` + `home-manager/master`. Unfree is opt-in per package (`allowUnfreePredicate` in `common/base.nix`).

## Layout

- `flake.nix` — `mkHost { host, hostModules?, hmModules? }` builds each `nixosConfigurations.<host>`. `specialArgs` passes `inputs` and `secretsPath = ./secrets`. `checks` builds every host's `system.build.toplevel`.
- `common/` — shared base:
  - `host.nix` — defines the `host.*` options struct (see below) and `imports`-ed everywhere via `base.nix`.
  - `base.nix` — what *every* host has (nix settings, user `dk`, fish, `services.fstrim` + `zramSwap`). Imports `host.nix` + `modules/theme`.
  - `common.nix` — fleet members: `base.nix` + `modules/wireguard`, `attic-cache`, `ssh-server` and the self-gated hardware modules; the `id_priv` agenix identity and the VPN-only `networking.hosts`.
  - `headless.nix` — server base; imports `base.nix`, `common.nix` + `modules/nginx`. Holds sshd, fail2ban (`control.dklaassen.de` lives in `modules/control`).
  - `desktop.nix` — desktop base; imports `base.nix`, `common.nix`. Sway/greetd, audio, steam, printing.
  - `modules/{nginx,nextcloud,stalwart,wg-easy,wireguard}/default.nix` — service modules.
- `common/implementers.nix` — implementer host -> wg-easy client address; `modules/implementer-git` is their forced-command git on olympus and hestia.
- `<host>/configuration.nix` — per-host: imports a base (`headless.nix` or `desktop.nix`) + service modules, sets the `host` struct, hardware/bootloader.
- `home-manager/` — `home.nix` + `modules/*`; wired into every host via `mkHost`. `hmModules` adds the desktop bundle to laptop/tower only.
- `secrets/` — agenix (`secrets.nix` recipient list + `*.age` files).

## The `host` struct (`common/host.nix`)

Single source of truth per host. `hostName` drives `networking.hostName`; `role` (`vps`/`laptop`/`tower`/`implementer`) seeds capability defaults and feeds assertions; also `stateVersion`, `gpu`, `display.primary`, `capabilities.*`, `theme.*`, `firewall.*`. The evaluated struct is forwarded to home-manager as the `host` arg. Assertions enforce invariants (e.g. `vps ⇒ gpu = none`, laptop/tower need `display.primary`). Set it in `<host>/configuration.nix`, derive downstream — don't hardcode hostname/stateVersion elsewhere.

## Module-arg conventions

Beyond `inputs`/`secretsPath` (specialArgs) and `host` (forwarded to HM), the **nginx module exports two `_module.args`** that service vhosts consume:

- `sslVhost` — a *function* `{ hsts ? true }: {...}` returning forceSSL + shared wildcard cert (+ HSTS header by default). TLS-only vhost: `"host" = sslVhost { } // { locations."/" = {...}; };`. Pass `hsts = false` when the vhost already emits Strict-Transport-Security itself (e.g. nixpkgs' Nextcloud module).
- `nextcloudSSO` — the oauth2-proxy `auth_request` gate. SSO-gated vhost **must** use `lib.recursiveUpdate`, not `//`, because both define `locations` and a shallow merge would drop one:
  ```nix
  "host" = lib.recursiveUpdate (sslVhost { } // nextcloudSSO) { locations."/" = {...}; };
  ```

`common/modules/backup` exports one the same way: `backupRepo` (`env`, `sources`, `retention`, `alertHook`, `stamp`), consumed by `mail-backup` and `orch-state-backup`.

Any module needing these args (`nginx`, `nextcloud`, `stalwart`, `wg-easy`, `headless.nix`; `mail-backup` for `backupRepo`) **imports the exporting module** (`../nginx`, `../backup`) (or `./modules/nginx`). NixOS dedups identical import paths, so multiple importers evaluate the module once — olympus importing it explicitly *and* via `headless.nix` is fine.

## SSO

One oauth2-proxy + one Nextcloud OAuth2 client gates all `*.dklaassen.de` vhosts. Login/callback live on the dedicated `auth.dklaassen.de` host; the parent-domain cookie (`cookie.domain = ".dklaassen.de"`) shares one session across `control`, `vpn`, etc. The Nextcloud client is the only non-declarative piece: created in Nextcloud's admin UI, its **redirect URI is immutable** (Nextcloud has no edit — changing it means delete + recreate, yielding a new `clientID` + secret). `clientID` is plaintext in `modules/nginx/default.nix`; the secret is `oauth2-client-secret.age`.

## agenix secrets

- **Single recipient**: every `.age` encrypts to the one `id_priv` key in `secrets/secrets.nix`; all fleet members set `age.identityPaths = [ "/home/dk/.ssh/id_priv" ]`, so any of them decrypts any secret at activation. Exception: the implementer hosts (`hephaestus`, `vulcanus`) never hold `id_priv`; each one's single secret adds its host key as a recipient and it decrypts with that key.
- Add a secret = append its filename to the `files` list in `secrets.nix`, then create `secrets/<name>.age`.
- Secret *content* is the raw value, single line (a WireGuard private key is just the base64 string — no `[Interface]`/`PrivateKey =`).
- **The user encrypts secrets themselves** (`cd secrets && agenix -e <name>.age`). Do not run the encryption for them. **Secret plaintext must never enter the model's context** — no bare `agenix -d`, `cat`, `head`, `od`, or piping into a file that then gets read. Decrypting *into an aggregate* is fine, because nothing sensitive comes back: `agenix -d <name>.age -i ~/.ssh/id_priv | wc -lc`, `| cksum`, `| grep -c`. Model configs around `privateKeyFile`/`configFile`/`age.secrets.<n>.path` references rather than inlining values. Public keys (e.g. WireGuard peer pubkeys, oauth2 `clientID`) are not secret and live in plain `.nix`.
- `nix flake check` does **not** decrypt anything — it only evals/builds and lints. It passes even when `.age` files are missing or undecryptable. A real decryptability check needs `agenix -d`, which requires the flake devshell for `agenix` on PATH: `nix develop --command sh -c 'cd secrets && agenix -d <name>.age -i ~/.ssh/id_priv | wc -lc'` (agenix only finds `id_rsa`/`id_ed25519` on its own) — exit 0 proves it decrypts, and the counts catch a stray trailing newline or a wrong length.
- **New `.age` files must be `git add -N`'d** (intent-to-add) or the flake won't copy them into the store and activation can't decrypt them — failure is silent until runtime (see *Verifying changes*). **Whenever the user creates a new secret, remind them to `git add -N secrets/<name>.age`.**

## WireGuard

Rulings and rejected alternatives: `decisions/vpn.md`; mechanics (addressing, tables, rule prefs, nft): the `modules/wireguard` header.

- **Mesh.** `olympus` is the hub; every host keeps an always-on *split* tunnel to it on the `olympus` interface (`vpn mesh on|off`; unit `wireguard-olympus`; `vpn mesh off` also drops any egress to direct). The node registry (`vpn.nodes`: octet, pubkey, `hub`/`exit`/`lan`/`tukl`) is the single source for addressing; peer public keys live there, private keys are `wg-<host>.age`.
- **Egress** is chosen per host at runtime, never in nix: `vpn egress direct|olympus|<host>|tukl`, backed by mutually exclusive `vpn-egress-*` units (+ `wg-quick-tukl`). `vpn status` and the i3status block show the exit and flag `inconsistent`. Fail closed throughout: a dead exit, a mesh restart, a failed switch or a plain `systemctl stop|restart` of an exit unit drops traffic (never direct; `vpn status` says `blocked`) until it recovers or `vpn egress direct`; dead exits also notify. Switches are gapless, and routes a local network pushes (DHCP option 121) cannot steer traffic around the tunnel. olympus itself has no exit. Every boot starts direct. With a mesh egress DNS goes through the tunnel to public resolvers (`egressResolvers`), and tukl brings its own.
- **Host exits** relay through olympus over GRE (the hub cannot hold more than one `0.0.0.0/0` peer per WireGuard interface, so each exit gets its own encapsulated link). Exit hosts forward and NAT, and refuse to let relayed traffic reach their own services or LAN.
- **tukl** is dialled directly by each host with its own RPTU config (`tukl` field in the registry, key `wg-tukl-<host>.age`). Never relayed, never offered to phones.
- **Home network** (hestia's LAN, real addresses) is a separate switch — `vpn home on|off` on hermes, `sudo systemctl start|stop vpn-home` on olympus — never implied by choosing hestia as exit. While on, it wins over a local LAN using the same prefix.
- **Phones** stay in wg-easy v15 (host network namespace; UI adds/removes them, no rebuild). Per-phone egress (olympus or a host), host reachability and home access are set on olympus with `sudo vpn-phone …`, keyed by the phone's public key; a new phone gets olympus's uplink, no hosts, no home. A phone whose exit is down has its traffic dropped; hosts may reach phones. A wg-easy admin is root-equivalent on olympus and the SSO gate admits any Nextcloud account — see the `modules/wg-easy` header.
- **sshd** runs on the hosts at boot, key-only, port 22 only on the mesh and, on the lan owner (hestia), from the home LAN (`modules/ssh-server`); stoppable like the other units.
- `checks.vpn` (`tests/vpn.nix`) is a multi-VM test (hub, two hosts, home router, phone, "internet") run by `nix flake check`. It does not cover tukl (no RPTU), the real wg-easy container, NetworkManager, polkit or notifications — check those on hardware.

## Backups

`common/modules/backup` owns the restic repositories and their verification; `common/modules/mail-backup` and `common/modules/orch-state-backup` move the bytes. The host struct carries one option — `host.backup.pull` (`[ "mail" ]` on hestia and hermes, a list of source names; non-empty ⇒ this host owns a local repo and pulls each listed source into it on its own). Everything else — repository path, cache dir, retention, check schedule, alert dir, each source's snapshot flags and max age — is fixed in `common/modules/backup` and handed out as the `backupRepo` module arg (`env`, `sources`, `retention`, `alertHook`, `stamp`), the same `_module.args` convention as nginx's `sslVhost`. Every repo is configured alike (one per owning host, since 2026-10-12), so none of it has anything to vary against. **The serving end is not a setting**: it keys on `services.stalwart.enable`, because only the host with the store can dump it — importing the module on a mail host is the opt-in.

- **Pull, not push.** hestia runs `mail-backup.service` 30 min after boot (`OnBootSec`, plus a weekly `OnUnitActiveSec` for a machine left running), streams the dump over ssh and files it as `--host olympus --tag mail` (`backupRepo.sources.mail.flags` — the writer and the freshness check read the same string). Run one by hand with `systemctl start mail-backup` — no sudo, it is in `userManagedUnits`.
- **Snapshot = `stalwart --export` / `--import`**, verified against the live server: no downtime, round-trips the fs blob store as well as the sqlite one, and stays valid across a store-backend change. It runs against a *store-only* toml generated from `services.stalwart.settings.{store,storage}`, because the service's own config references `/run/credentials/stalwart.service/*` and only resolves inside that unit's namespace.
- **One forced-command ssh key** — `command="mail-backup-channel",restrict` on the existing `keys/id_priv.pub`, with exactly two verbs (`stalwart-export`, `stalwart-import`) read from `$SSH_ORIGINAL_COMMAND`; olympus sets `PermitRootLogin = "forced-commands-only"`. Verbs are `<service>-<verb>` so another service can share the key. They are a wire protocol between the two hosts: **switch olympus before hestia** when they change. That key cannot get a shell or read anything else, and grants nothing `id_priv` (the sole agenix recipient) did not already have.
- **Verification is not optional.** `restic-check.service` + weekly timer (`Persistent`, 30 min jitter) fails on either way a backup lies: `restic check --read-data-subset=10%` for rot — no `--with-cache`, since trusting the local metadata cache is what would hide a damaged index — and a snapshot-age test per pulled source (`sources.<n>.maxAgeDays`, 14 for mail), because a repository nothing writes to any more passes `check` forever. `systemctl start restic-check` runs one by hand, no sudo.
- **Failures are announced.** Every backup unit merges `backupRepo.alertHook`: `OnFailure=backup-alert@%n.service` (journal excerpt + critical `notify-send` to dk, where agora does not run. Where it runs, agora's health cell sends the note from the stamp) plus an `ExecStartPost` that clears the flag on success. The alert writes `/var/lib/backup-alerts/<unit>` — nothing polls it, but that stamp is what survives a failure nobody was logged in for (`ls /var/lib/backup-alerts`). There is no flag to turn this off. A run that really saved (or a check that passed) writes its time to `/var/lib/backup-stamps/<unit>` (`backupRepo.stamp`): a skip clears the alert stamp, so only this file says how old the last real backup is. agora's health cell reads both folders. `restic backup`/`forget`/`check` all pass `--retry-lock`, so the two jobs colliding after a boot is a wait, not a failure.
- **orch-state** — archived 2026-12-08, no host pulls it; the existing snapshots stay, restore per the module header. Was (`orch-state-backup.service`, hourly, `Persistent`, idle I/O, keep-last 2, max age 3 d): hestia's `~/deploy/{orchestrator,coordinator}/state` and `~/night/orchestrator/{state,logs}` as `--host hestia --tag orch-state`. The WAL databases are snapshotted as dk with `VACUUM INTO` (`orch-state-snapshot`, into `/var/lib/orch-state-snapshot`) and the live `.db`/`-wal`/`-shm` are excluded; secrets/ is included (the repo is encrypted). hermes runs the snapshot on hestia over ssh as dk, rsyncs into `/var/lib/orch-state-mirror` and backs that up; unreachable = skip (exit 75). `--prune` at most daily, 07–21 h. **Switch hestia before hermes.** `decisions/orch-state-backup.md`.
- **Restore**: `sudo mail-restore` lists snapshots and refuses to act; `sudo mail-restore [--snapshot ID] --yes` performs it. olympus stops stalwart, renames the live store to `/var/lib/stalwart/data.bak-<timestamp>` (never deletes, and puts it back if the import fails), imports, restarts. Clear the `.bak-*` dirs by hand once a restore is confirmed good.
- **Repository**: `/var/backup/restic`, `0700 root`, password in `restic-repo-pass.age` — keep a copy off this host, it is not inside the repo it protects. `restic init` runs on the first backup; `sudo restic-repo <args>` is the interactive handle (`snapshots`, `check`, `restore`). Retention is `--keep-daily=7 --keep-weekly=5 --keep-monthly=12` applied per `--group-by host,tags`, so a second source can share the repo without evicting mail snapshots.

## Hot-swapped apps

`common/modules/hot-swap` runs apps whose binary is *not* in the store (control on olympus; the orchestrator and the coordinator are mothballed, no host imports them or `hot-swap/vhosts.nix`, `decisions/orchestrator-retired.md`; `hot-swap/apps.nix` is the placement, `decisions/hot-swap.md`, `decisions/control.md`): `<app>.service` (as dk) execs `~/deploy/<app>/current/bin/<app>`, and `<app>-swap.service` moves `current` to the version in `~/deploy/<app>/want`, health-checks `127.0.0.1:<port>/healthz` and rolls back. Both are in `userManagedUnits`. The port accepts only the hub; olympus serves `<app>.dklaassen.de` through `hot-swap/vhosts.nix` (VPN ACL + Nextcloud SSO, `hotSwap.sso`). Exception: `control` runs on olympus itself, binds loopback, is sandboxed and has its own public vhost without SSO (`modules/control`). A new app version is never a switch; a switch is only for the unit, port or vhost.

## Calendar & contacts (desktop)

`home-manager/modules/calendar` is a CalDAV/CardDAV pipeline (in the desktop HM bundle only): **pimsync** syncs every Nextcloud calendar/addressbook into a local vdir, **khal** reads the calendars (the i3status next-appointment block + `ikhal`), **khard** the contacts. Built on home-manager's `accounts.{calendar,contact}` registry — one account definition feeds both the sync engine and the CLI clients.

- **Calendar/contacts ≠ files.** This module is calendars/contacts only; arbitrary file sync stays in `../nextcloud-sync` (`nextcloudcmd`, Nextcloud Files/WebDAV). Same server (`nextcloud.dklaassen.de`), different protocols — complementary, both run.
- **Secret reuse.** Auth reuses the `nextcloud-cmd` app password (declared in `../nextcloud-sync` via the **home-manager** agenix module — `inputs.agenix.homeManagerModules.default`, decrypted to `$XDG_RUNTIME_DIR/agenix`, *not* the system `/run/agenix`). No new `.age`. `passwordCommand` wraps `cat` in `sh -c` because that path string contains a literal `$XDG_RUNTIME_DIR`. The module therefore depends on `../nextcloud-sync` being in the same bundle.
- **Multiple calendars under one account:** pimsync `extraPairDirectives = collections all` discovers them; khal `type = "discover"` loads each discovered subdir as its own calendar.
- **`primaryCollection`** sets only khal's `default_calendar` (the target for *new* events) — it must name a real discovered subdir (`ls ~/.local/share/calendars/nextcloud/`), not the account name, and never restricts which collections load.
- **pimsync ships no scheduler** (neither the HM module nor the nixpkgs package; the `interval` directive is daemon-only and inert under one-shot `sync`). Driven by a one-shot `pimsync sync` systemd-user service + timer, ordered after `agenix.service`. First run is manual (`pimsync sync`) to perform collection discovery before the vdir/khal show anything.

## Commands

```sh
nix flake check                        # eval + build every host's toplevel, + statix lint, + nvim startup test, + vpn VM test (needs KVM)
nix develop                            # devShell with `agenix`, `statix`, `deadnix`, `nixd`, `nixfmt` on PATH
nixos-rebuild switch --flake .#<host>  # explicit per-host
```

`checks.statix` lints the whole tree and fails the flake check on any lint. `statix.toml` lists the
lints this repo declines: `repeated_keys` (its rewrite buries the option path the NixOS docs name)
and `empty_pattern` (`{ ... }:` is the module header idiom).

- olympus, hermes and hestia have no automatic GC; `host.keepGenerations` only caps bootloader entries. Collect by hand: `sudo nix-collect-garbage --delete-older-than 30d`. The implementer hosts collect weekly (`common/implementer.nix`).

## Verifying changes

The flake builds from the **git tree**, so Nix ignores untracked files entirely. After creating any *new* file (a module under `common/modules/`, a new `*.age` secret, etc.), make it visible with `git add -N <path>` — *intent-to-add*: registers the path (and its working-tree content) so Nix sees it, **without** staging it for commit. This is the one git-staging operation that's allowed automatically; never `git add` content, `git rm`, or `git commit` without explicit instruction.

When commits *are* requested: many small commits, one logical change each — a fix and its revert-worthy siblings never share a commit with unrelated cleanup. A change's own documentation is part of that one logical change: the module comments, the `decisions/` file and index line, and the `TODO.md` entry it closes go in the *same* commit as the code — don't split docs out. Message is one line, lowercase, prefixed with the module/host it touches (`sway: drop …`, `hestia: install …`), stating the *what* (the *why* belongs in the code comment or the decision file), plus the `Co-Authored-By: Claude` trailer.

Forgetting `-N` fails in two different ways:
- a new **`.nix`** file → `nix flake check` errors loudly: *"Path '…' in the repository … is not tracked by Git"*.
- a new **`.age`** secret → **silent**: `nix flake check` still passes (it never decrypts), but at activation agenix finds no source file, so `/run/agenix/<name>` is absent and the consuming unit fails (e.g. `cat: /run/agenix/<name>: No such file or directory`).

Checklist for a change that adds a secret:
1. Append the filename to the `files` list in `secrets/secrets.nix`.
2. `cd secrets && agenix -e <name>.age` — **the user** encrypts; content is the raw single-line value.
3. `git add -N secrets/<name>.age` (and any new `.nix` modules) so the flake copies them into the store. **Remind the user of this step.**
4. Verify: the `.age` file exists and is tracked — `git ls-files --error-unmatch secrets/<name>.age` — and decrypts to the expected shape, via an aggregate that reveals nothing: `nix develop --command sh -c 'cd secrets && agenix -d <name>.age -i ~/.ssh/id_priv | wc -lc'` (expect 0 newlines for a single-line value).
5. `nix flake check` — eval/build every host.
6. `sudo nixos-rebuild switch --flake .#<host>`, then `systemctl status <unit>` for any service that consumes the secret.

### Previewing Waterfox UI changes

`window.cfg`/`userChrome.css` changes are checked by screenshot before a switch, with `home-manager/modules/waterfox/preview.sh` (a headless sway running the working tree's build, throwaway profile):

```sh
sh home-manager/modules/waterfox/preview.sh start <scratch>/wf   # prints the sway and waterfox PIDs
sh home-manager/modules/waterfox/preview.sh shot  <scratch>/wf a # -> <scratch>/wf/a.png, Read it
sh home-manager/modules/waterfox/preview.sh stop  <scratch>/wf
sh home-manager/modules/waterfox/preview.sh live  <scratch>/wf   # same build on the real display, opened on workspace 1 (or a workspace given after <scratch>/wf), for the user to review
```

- The user's own Waterfox and sway are running: stop instances **by recorded PID only**, never `pkill waterfox` or a globbed sway socket.
- No input reaches the headless output (`swaymsg seat … cursor` and `wlrctl` both do nothing), so a click-behaviour check is left to the `live` review.
- `dump()` is silent (`browser.dom.window.dump.enabled` is off). To read geometry or state from `window.cfg`, write it to a file temporarily: `win.IOUtils.writeUTF8(path, JSON.stringify(el.getBoundingClientRect()))` (`IOUtils` is not in the autoconfig scope, only on `win`). Feature errors go to the browser console, not to `wf.log`.
- Crop and enlarge for detail: `nix-shell -p imagemagick --run "magick a.png -crop 260x70+0+930 -scale 300% a-crop.png"`.

## Deploy protocol

- `nix flake check` green before any switch.
- Cross-host ordering: when the mail-backup ssh channel verbs change, **switch olympus before hestia** — they are a wire protocol (see *Backups*).
- Remote hosts: verify secret decryptability and a console/recovery path before rebooting; nothing in the base touches sshd or the WAN interface, but the SSO/oauth2-proxy units may be degraded until the Nextcloud client is wired up.
- Snapshot a ref (a tag, or note the SHA) before any risky git operation (rebase, reset, history rewrite).

## Decision & backlog tracking

- `TODO.md` is the backlog; `DECISIONS.md` is an index of settled questions, one line per ruling, linking into `decisions/<topic-slug>.md` (rationale, rejected alternatives, a *revisit if* condition). The index line carries the ruling itself, so most lookups end there.
- **Capture rule**: when the user rules on something — in chat, mid-task, anywhere — write `decisions/<slug>.md` and its index line before moving on, provenance-tagged `[USER <date>]`. Agent-verified findings that settle a question (e.g. overturning an audit claim) get `[AGENT <date>]` entries.
- **Read rule**: before proposing or reverting behaviour in an area, scan the `DECISIONS.md` index; open a linked file only when the rationale or revisit-condition matters.
- A ruling that changes is amended **in place** — old ruling stays in the file as history — so one file is always the current answer to one question.
- Closing a `TODO.md` item: check it off in place with date, commit, and the command that verified it; don't delete it.
- Don't duplicate what the repo already records: a constraint that lives in a module header stays there — a decision file is for rulings that span files or would otherwise be re-litigated from chat.

## Style

Modules carry substantial header/section comments explaining *why* (trade-offs, manual prereqs, gotchas) — match that when editing. That licenses the *module header*, not every edit inside one: comments added alongside a change should be as short as the point requires, a few lines at most. Write the command or the constraint; drop the framing, the restatement of what the code says, and the justification for the design (that belongs in the chat or the commit message). Assume the reader knows nix. Keep the `host` struct authoritative; prefer deriving from it over per-host literals.
