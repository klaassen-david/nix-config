# TODO — tactical backlog

Audited against the tree on **2026-08-31** (at `c70ff62`); line references are
valid at that commit. Restructured 2026-09-07: split out of the old README —
settled questions moved to [DECISIONS.md](DECISIONS.md) → `decisions/`.

**Markers**

- `[auto]` — Claude can confirm the fix mechanically: `nix flake check`,
  `nix eval`, a grep for the absence of the pattern, `systemctl status`, a
  file existing. No human in the loop.
- `[manual]` — needs eyes or a stopwatch: something rendering on a screen, a
  glyph, a battery drain figure, a server-side setting in someone else's web
  UI, or state that only exists on a host this session cannot reach.
- `[USER]` / `[AGENT]` — who ruled or verified.

Two hosts are reachable from where these checks run (hestia); **hermes-only**
facts (swap size, panel behaviour, battery drain) are called out where they
gate an item.

**Closing an item**: check it off in place with date, commit, and the command
that proved it — don't delete it. Longer closed-arc narratives sit in *Closed*
at the bottom.

---

## Priorities

Ranked by value-to-effort. Each expands in its own section below.

1. **Vaultwarden** — olympus already has the nginx/SSO/agenix plumbing; real
   sync semantics beat `.kdbx` conflict copies.
2. **stylix** — `host.theme` is already scaffolded for it and currently dead.
3. **offsite copy of the restic repo** — the repository is now verified and
   alerts on failure, but it is still a single copy on one desktop.

---

## Reliability & alerting

- [ ] **the backup is a single copy on one desktop** `[manual]`
  `/var/backup/restic` lives only on hestia. A house fire, a disk failure, or
  a mistaken `rm` takes olympus's mail *and* its only backup. The repo
  password is already documented as needing to survive losing hestia
  (`backup/default.nix:54-59`) — the repo itself deserves the same. Options: a
  second `restic copy` target (external disk, or a rented S3/B2 bucket), or a
  `restic-repo copy` cron to a drive that is normally unplugged. The copy job
  is `[auto]`-checkable; "is the offsite copy actually offsite" is not.
  [USER to pick target]

- [ ] **crash-capture on laptops — lift the lid gate?** `[manual]` (hermes-only)
  hermes runs `host.debug.crashCapture` since a PID-1 panic during shutdown on
  2026-10-06 left only a pstore tail (journal unsynced for the last 5 min).
  On `capabilities.lid` hosts `common/modules/crash-capture` skips
  `hung_task_panic` (report only) and `RuntimeWatchdogSec`. To lift the
  watchdog gate: arm it by hand (`systemctl edit` → `RuntimeWatchdogSec=30s`),
  then lid-close suspend and `systemctl hibernate` each resume without a reset.
  To lift the hung-task gate: no `blocked for more than` in
  `journalctl -k -g hung_task` across a month.

- [ ] **host/disk alerting** `[auto]` units / `[manual]` delivery
  No uptime, disk-usage, or service-failure alerting on olympus at all. The
  backup jobs have a pattern to copy (`backup-alert@` + the stamp directory
  the bar polls, `common/modules/backup`), but it lives on hestia and covers
  backup units only. olympus needs the same `OnFailure=` on the important
  units (stalwart, nextcloud, nginx, oauth2-proxy) plus a disk-usage timer,
  and — being headless — a transport that is not a desktop notification.

## Security

- [x] **drop the `nixpkgs-php` flake input** `[auto]`
  *Closed 2026-12-14: the `ec5f00b` lock update brought php84 8.4.28, input and
  `phpPackage` line removed. Verified: the command below prints `8.4.28`.*
  Pins Nextcloud's PHP to the nixpkgs master fix for CVE-2026-109618/-109619
  (2026-10-22). Once nixos-unstable has php84 >= 8.4.27 (`nix flake update
  nixpkgs-unstable`), remove the input and the `phpPackage` line in
  `common/modules/nextcloud`; keep `session.upload_progress.enabled = 0`.
  Verify: `nix eval .#nixosConfigurations.olympus.config.services.nextcloud.phpPackage.version`.

- [ ] **extend the sshd hardening** `[auto]`
  `headless.nix:40-49` already restricts users and disables password/root
  login. Not set anywhere: `KexAlgorithms`, `Ciphers`, `MACs` allowlists,
  `AllowAgentForwarding no`, `AllowTcpForwarding` scoping, `MaxAuthTries`.
  Apply the same block to the desktops' sshd (since 2026-10-02 it runs at boot,
  mesh + home LAN only, `modules/ssh-server`) rather than only olympus.
  Verify: `nix eval` the rendered `sshd_config`.

- [ ] **desktops disable reverse-path filtering** `[auto]` eval / `[manual]` VPN
  `common/desktop.nix:47` sets `checkReversePath = false`; `headless.nix:37`
  keeps it `true`. Since the 2026-10-02 vpn rework the desktops are exits and
  `modules/wireguard` asserts it is not `true` (strict drops GRE-decapsulated
  relay traffic); `"loose"` is compatible. Try `"loose"` and run `checks.vpn`.

- [ ] **exits: refuse the home router's WAN address too** `[auto]` eval / `[manual]` VPN
  Relayed traffic through hestia is refused the home LAN (`lan4`/`lan6`) but
  not the router's public address, so its WAN-side services (hairpin, port
  forwards) are reachable by any device exiting via hestia — phones included.
  Needs the WAN address from a source the exit can trust (a DDNS name in the
  `vpn.nodes` registry, resolved by `vpn-languard`). Found by the 2026-10-02
  audit (M6). Verify: VM subtest with a WAN-side service on homerouter.

- [ ] **SSO: restrict vpn.dklaassen.de to dk** `[manual]` account data
  oauth2-proxy admits any Nextcloud account, and a wg-easy v15 admin is
  root-equivalent on olympus. Gate the vpn vhost (or all vhosts) to dk's
  account (email or Nextcloud group). Needs the account's email/group.

## Bugs

- [ ] **hestia hard lockups — does the 280 W GPU cap hold?** `[manual]`
  13× Xid 79 ("GPU has fallen off the bus") between 2026-06-21 and 2026-09-07,
  across unrelated workloads; diagnosed as transient power delivery on a 750 W
  PSU feeding a 370 W 3080 + 3900X. `host.gpuPowerLimitWatts = 280` is the test
  (`common/modules/nvidia-power-limit`). Needs a month of normal gaming to call.
  Clean ⇒ keep the cap or replace the PSU and lift it; still crashing ⇒ the card
  or the BIOS (still launch `A.00`, 2020-05-15). Rationale and rejected causes in
  [decisions/hestia-gpu-lockups.md](decisions/hestia-gpu-lockups.md).
  Verify the cap is live: `nvidia-smi -q -d POWER | grep 'Current Power Limit'`.

- [ ] **the wallpaper path is hand-placed and hardcoded** (confirmed in tree)
  `sway/default.nix:132`: `exec mpvpaper ${host.display.primary}
  /home/dk/wallpaper/current` depends on a file no module puts there, and
  hardcodes a path while `host.theme.wallpaper` (`host.nix:146-149`) exists
  and is read by nothing. Folded into the stylix item. `[auto]` for the
  option being read; `[manual]` for "a wallpaper is actually on screen".

- [ ] **Ctrl+Shift+F2 (VT switch) makes the sway bar disappear** `[manual]`
  Reported from use, not reproducible by reading the config — the bar is a
  swaybar with `hidden_state hide` / `mode dock` (`sway/kanshi.nix:57-60`), so
  a suspect is the mode being lost across a VT switch rather than the bar
  dying. Next step: `swaymsg -t get_bar_config` before and after, plus the
  sway log.

## Desktop & UX

- [x] **nvim as the default editor for text files** `[auto]`
  *Closed 2026-09-07 (`cb7f930`, `desktop/default.nix`):
  `xdg.desktopEntries.nvim-ghostty` (`ghostty -e nvim %F`; not named
  `nvim.desktop` to avoid colliding with neovim's own entry in the profile)
  mapped from the five types. Verified after switch: `xdg-mime query default
  text/plain` → `nvim-ghostty.desktop` (all five types), and `xdg-open` on a
  .txt opened nvim in ghostty.*
  `$EDITOR` is already nvim (`nvim/default.nix` sets
  `programs.nixvim.defaultEditor = true`). Missing is the *graphical* half:
  `desktop/default.nix:44-67` maps `xdg.mimeApps` for mail, LibreOffice and
  PDFs, but nothing for `text/plain`, so `xdg-open foo.txt` falls through.
  nvim ships a terminal-only `.desktop` entry, so this wants a small
  `ghostty -e nvim %f` wrapper entry (`xdg.desktopEntries.nvim`) mapped from
  `text/plain` and the handful that follow it (`text/markdown`,
  `application/json`, `text/x-shellscript`, `text/x-nix`). Verify:
  `xdg-mime query default text/plain` and an actual `xdg-open` after a switch.

- [ ] **bar: pin ghostty's font to the bar's** `[auto]`
  The bar renders with `pango:FiraCode Nerd Font Propo` (`sway/kanshi.nix:57`);
  ghostty sets no `font-family`, so the terminal falls back to its bundled
  JetBrains Mono plus *Symbols Nerd Font* for the icon range. Both cover the
  Material Design glyphs the bar uses — verified with `ghostty +show-face`
  against the TTF cmap — so today they agree only by coincidence of that
  fallback. Setting `font-family = "FiraCode Nerd Font Mono"` (already
  installed via `home-manager/modules/desktop` + fontconfig) makes bar and
  terminal the same face. Verify: `ghostty +show-face` reports the resolved
  face.

- [x] **bar: reuse the status viewer for the wg-quick tunnels** `[auto]`
  `unit-status-view` takes the unit as an argument — its own header says the
  tunnels can reuse it verbatim (`unit-status-view.nix:29-30`) — and the
  tunnels are hand-toggled units in `host.userManagedUnits`
  (`wireguard/default.nix:152`) exactly like `sshd`. A `service_status` block
  per client interface, modelled on the sshd one
  (`i3status-rust.nix:309-347`), is a few lines each and makes "is the VPN up"
  answerable from the bar.
  Closed 2026-10-02 on `vpn-egress`, `i3status: show the vpn exit`: superseded —
  the wg-quick olympus tunnel is gone; one block shows `vpn status` (exit, home,
  down). Verified: `nix build .#checks.x86_64-linux.hermes`.

- [ ] **agora: take over notifications from swaync** `[manual]`
  On branch `agora` since `4b91c35` (merged on the user's word, 2026-12-21):
  agora's unit gets `--notifications` and the D-Bus activation file,
  `Mod1+m` opens agora and `Mod1+n` its notification center (since
  2026-12-22), swaync and its key stay only where agora is off, and `backup-alert@` sends no `notify-send` where agora
  runs (`decisions/agora.md`). hermes first, then hestia: `nix flake check`,
  `sudo nixos-rebuild switch --flake .#<host>`, then set
  `toggle_sway_key = "Mod1+m"` in `~/.config/agora/agora.toml`.
  Verify:
  - `busctl --user status org.freedesktop.Notifications`: agora's PID
    (`systemctl --user show -p MainPID agora`). If it names another, roll
    back.
  - `systemctl --user restart kdeconnect` (or log out and in).
  - `notify-send test`: a popup at the top right. `Mod1+n` opens agora's
    center, `Mod1+m` agora.
  - On a failed unit's note, "restart" asks through soteria (hermes: an
    empty Confirm, then the finger).

- [ ] **agora: go live on hermes** `[manual]`
  The series is in (`home-manager/modules/agora`, `decisions/agora.md`). Its
  flake input is the mirror on olympus, pushed on 2026-12-06, and the lock
  names agora `e551b35` of that day, an agora with arc 4 (agora Q362 [USER
  2026-12-06]). A newer agora: `git -C ~/code/agora push origin main`
  (`origin` is `olympus:code/agora`), then `nix flake update agora` here.
  In order:
  the host files are in `~/.config/agora/` (copied from agora's
  `examples/hosts/<host>/` by the supervisor on 2026-12-05, agora Q349; the
  module writes no config; `agora check-config` checks them);
  `rm ~/.config/systemd/user/agora.service` if a hand-copied unit is there
  (home-manager links its own unit to that path; none there on 2026-12-05);
  `nix flake check`; `sudo nixos-rebuild switch --flake .#hermes` (sd-switch
  starts the new unit, since the active `graphical-session.target` wants it).
  hestia has agora by default too (agora Q347): the same steps there with
  `.#hestia`. Its switch starts agora.service, turns playerctld off, and its
  bar's VPN block reads agora; swaync keeps Mod1+n.
  Verify:
  - `systemctl --user status agora`: active.
  - `Mod1+m` opens agora, `Mod1+Shift+n` starts quick mode, and the media
    keys drive a player.
  - `agora about`: `armed: yes`.
  - The three bar blocks (charge limit, power profile, VPN) show a value; the
    first two switch on a click, the VPN block's middle click opens agora's
    VPN panel.

- [ ] **agora: arc 4 on hermes and hestia (displays)** `[manual]`
  After "agora: go live on hermes". The series is in (agora Q351 [USER
  2026-12-06]) and turns kanshi off where agora runs, so the lock must name
  an agora with arc 4. The profiles are in each host's `~/.config/agora/widgets.toml`
  (copied by the supervisor on 2026-12-05, agora Q349): `agora check-config`
  checks them. Without them agora applies "no profile", every screen at its
  best mode, side by side.
  Then `nix flake check` and `sudo nixos-rebuild switch --flake .#hermes`
  (`.#hestia` there).
  Verify:
  - at login `agora timings` says "display: first layout applied", and the
    display cell names the profile (`hermes-solo` alone).
  - the brightness keys step the backlight by 5 %, Ctrl with them the
    temperature by 275 K, Shift the brightness by 5 %, Mod4+p blanks the
    screens until the next input.
  - a dock with the BenQs gives `hermes-work-02` within a second.
  - the bar's display block: the glyph alone at 6500 K and 100 %, the values
    after Ctrl or Shift with a brightness key, a left click resets them and
    sets the backlight to 0 %.
  - lid closed, externals unplugged: no output lights up.
  - hestia: `hestia-home` with the Philips at 3840x2160@240Hz, the bar and
    its tray on DP-3 and DP-1, workspaces 1, 2, 3 on DP-1, DP-3, HDMI-A-1.

Decided: [decisions/theming-stylix.md](decisions/theming-stylix.md).

- [x] **wire up stylix from `host.theme`** `[auto]` consumers / `[manual]` looks
  Single source of truth for colorscheme/fonts/wallpaper across sway, ghostty,
  nvim, zathura and gtk, driven from `host.theme` (`host.nix:136-150`). State
  today: `host.theme.{base16,opacity,wallpaper}` are declared and read by
  **nothing** (`grep -rn 'host.theme' --include='*.nix' .` shows no
  consumers) — pure scaffolding. Absorbs two other items: the hardcoded
  wallpaper path (`sway/default.nix:132`) and ghostty's `background-opacity`.
  Verify: the same grep must show consumers, and `nix flake check` must build
  all three hosts.
  *Wired 2026-11-03 (`common/modules/theme`, `home-manager/modules/theme`;
  `nix flake check` green): explicit targets, console on every host; sway bar,
  i3status blocks, swayosd and Waterfox read `config.lib.stylix.colors`;
  ghostty opacity is `host.theme.opacity`. Still open: the `[manual]` looks
  after a switch (ghostty, nvim, GTK/Qt apps, bar, tofi, swaync, swayosd).*
  *Closed 2026-11-04 (`ef7ca09..46526a8`): looks confirmed by hand after the
  switch [USER 2026-11-04], cursor (Adwaita) and bar icons (11pt) kept as they
  are. Follow-ups folded in: Thunderbird/Waterfox theme add-on, prefer-dark
  from polarity, hand-tuned sizes with stylix font families, zathura fully on
  stylix, bar text-only state colours. Verified: `grep -rn 'host.theme'
  --include='*.nix' .` shows consumers (`common/modules/theme` reads
  `config.host.theme`, sway the wallpaper), `nix flake check` green on all
  three hosts.*

## Browser — Waterfox

Decided: [decisions/browser.md](decisions/browser.md). Packaged and installed on
both desktops; not the default yet.

- [x] **switch hermes/hestia to Waterfox** `[manual]` — after the stylix item.
  1. Before the first start of the packaged build, carry the evaluation profile
     over (tabs, tree, extension data): `cp -a ~/.cache/waterfox-eval/profile/.
     ~/.config/waterfox/default/` — skip `user.js`/`chrome/userChrome.css`, home-manager
     owns those.
  2. `host.browser = "waterfox"` per host; switch; relogin (sway startup entry).
  3. Check by hand: Ctrl+T/Ctrl+L/Escape, Tab engine cycling, Ctrl+Alt+arrows,
     Ctrl+E + F11, a `window.open` popup still shows its address bar.
  4. Delete the evaluation leftovers: `~/.cache/waterfox-eval/` (and the
     session's scratchpad harness).
  *hestia 2026-11-04: steps 1, 2 (`98d6b19`) and 4 done; the open tabs came
  over from Firefox's session with the Sidebery tree converted to Waterfox's
  (98 tabs, 6 pinned, 28 child links; checked headless before installing).
  Open: step 3 by hand.*
  *hermes 2026-11-04: profile prepared in `~/.config/waterfox/default` from
  Zen's session (362 + 4 tabs, 8 pinned; the second window without its pinned
  tabs, Zen's empty placeholder tabs dropped; Sidebery tree converted, 11 + 3
  child links) and Zen's cookies (schema 17, as Waterfox's; checked headless
  that they load and are not reset). `host.browser` set. Open: switch, step 3.*
  *Closed 2026-11-04 (`98d6b19`, `1507291`): both hosts run the packaged
  Waterfox from `~/.config/waterfox`. Verified: `nix flake check` green;
  headless restore of both converted sessions; on hermes all 2403 Zen cookies
  present (sqlite diff by host/name/path/originAttributes, 0 missing). Logins
  that lived in site storage (IndexedDB/localStorage) did not come over: Zen's
  storage is a newer format (Gecko 159, storage 2.4 vs Waterfox's 153 / 2.3),
  so [USER 2026-11-04] chose re-login over copying it. Step 3 is not confirmed;
  the bumps item below carries it.*
- [ ] **Waterfox bumps** `[manual]` — `package.nix` has the steps; `window.cfg`
  patches browser internals (`_loadURL`, `BrowserCommands.openTab`,
  `endLayoutExtend`, toolbox position), so re-run the checks in step 3 above.

## Passwords & keyring

Decided: [decisions/password-manager.md](decisions/password-manager.md). Two
layers usually conflated; they stay separate items.

- [ ] **Secret Service provider** `[auto]`
  (`org.freedesktop.secrets` over D-Bus) — what apps read and write tokens
  from. Nothing provides it today. Path of least resistance on sway:
  `services.gnome.gnome-keyring.enable`, run as a session daemon
  (`--components=secrets,ssh`), unlocked by the login password via
  `pam_gnome_keyring` in the **greetd** PAM service
  (`security.pam.services.greetd.enableGnomeKeyring = true`, alongside the
  existing `security.pam.services.swaylock` at `desktop.nix:96`). Verify:
  `busctl --user list | grep secrets` plus the PAM stack in the built config.

- [ ] **Vaultwarden on olympus** `[auto]` wiring / `[manual]` clients syncing
  Build notes:
  - vhost shape is `sslVhost { }` from `common/modules/nginx` — but **do not**
    put it behind `nextcloudSSO`: the mobile/browser clients speak the
    Bitwarden API and cannot pass an `auth_request` gate. Gate `/admin` only,
    or leave `/admin` disabled and set no admin token at all.
  - new agenix secret for the admin token; remember `git add -N`.
  - the desktop module currently ships **Proton Pass** — [USER] decides at
    cutover whether it goes or stays as a second, unrelated vault.
  - fingerprint unlock: hermes has `fprintd` (`common/modules/fingerprint`),
    which the Bitwarden desktop client can use.
  Verify: `systemctl status vaultwarden` + vhost + secret wiring.

## Energy (hermes)

`nixos-hardware`'s `framework-16-7040-amd` is imported (`flake.nix:101`),
bringing `amd_pstate=active` and `power-profiles-daemon` — and
`sway/i3status-rust.nix:78-96` drives it, reconciling the profile on lid/AC
transitions. What is left, roughly by impact:

- [ ] **panel: amdgpu adaptive backlight (ABM)** `[auto]` param / `[manual]` colour
  `amdgpu.abmlevel` is absent from hermes's evaluated `kernelParams`.
  `boot.kernelParams = [ "amdgpu.abmlevel=1" ]` (levels 0–4) is panel-side
  backlight reduction with a compensating contrast shift: real savings for a
  minor colour-accuracy cost, runtime-togglable via the connector's
  `panel_power_savings` sysfs attribute, so it can be flipped on battery only
  — the existing AC/lid reconcile script is the natural place.

- [ ] **bluetooth radio is powered at every boot** `[auto]`
  `hermes/configuration.nix` sets `powerOnBoot = true` (confirmed by eval)
  whether or not anything ever pairs; blueman toggles it on demand anyway.
  Flip to `false`. Verify: `bluetoothctl show` / `rfkill list` after a reboot.

- [ ] **wifi powersave is off fleet-wide** `[auto]` setting / `[manual]` latency
  `common/modules/wifi/default.nix:32` sets `powersave = false` deliberately,
  to avoid latency spikes (`:11`). A 100%-of-the-time radio cost for a
  sometimes-problem. Re-measure under the current stack, or enable it on
  battery only via a NetworkManager dispatcher script — the lid/AC machinery
  for "on battery" already exists.

- [ ] **suspend depth: s2idle drains** `[auto]` once run on hermes
  The 7040 Framework has no S3, so suspend is s2idle and still burns ~1%/h;
  the lid path ends in `systemctl suspend` (`common/modules/wifi/default.nix:88`),
  so a forgotten closed laptop drains for days. Switch to
  `systemctl suspend-then-hibernate` with `HibernateDelaySec` ~2h.
  Swap was too small for an image: partition 8.8 GiB vs 30.7 GiB RAM
  [AGENT 2026-09-26]. Now a 32 GiB swapfile at priority 1
  (`hermes/configuration.nix`, decisions/hibernate-swapfile.md) — no
  `resume=`/`resume_offset=`: with systemd initrd on EFI, systemd-sleep stores
  device + offset in the `HibernateLocation` EFI variable and the initrd
  resumes from it [AGENT 2026-09-30, systemd 261 man pages].
  [USER 2026-09-30] Hibernate + resume works via the EFI variable (no
  `resume_offset` needed); the first test woke on a keypress (ACPI S4), now
  `HibernateMode = "shutdown"`, with progress on tty12 (hibernate-console).
  **Retest after switching**: `systemctl hibernate` → tty12 shows progress,
  the power LED goes off, a keypress does nothing, the power button resumes.
  [USER 2026-09-30] Lid close now runs `suspend-then-hibernate`,
  `HibernateDelaySec = "1h"` (decisions/hibernate-swapfile.md); the docked
  early-exit stays ahead of it.
  [USER 2026-10-03] Reverted: no automatic hibernation. Lid close is plain
  `systemctl suspend` and `HibernateDelaySec` is unset; hibernation is manual
  (`systemctl hibernate`), which the swapfile + `HibernateMode = "shutdown"`
  still serve. So s2idle drain on a forgotten closed lid is back — the item
  stands, minus `suspend-then-hibernate` as the fix. **Close when**: the retest
  above passes.

- [ ] **panel self-refresh (PSR) is disabled** `[manual]` hangs / static-screen drain
  [AGENT 2026-09-26] hermes boots with `amdgpu.dcdebugmask=0x10`
  (`DC_DISABLE_PSR`), set by nixos-hardware's `framework/16-inch/common/amd.nix`
  as a workaround for PSR hangs
  ([drm/amd#3647](https://gitlab.freedesktop.org/drm/amd/-/issues/3647)), not
  by this repo. Retest on the current kernel (6.18): append
  `amdgpu.dcdebugmask=0` (later cmdline values override), confirm with
  `cat /sys/module/amdgpu/parameters/dcdebugmask`, run for a few days, revert
  on the first freeze or slowdown.

- [ ] **measurement & housekeeping** `[manual]`
  `powertop` for auditing (per-device tunables, wakeup offenders).
  `powerManagement.powertop.enable = true` auto-applies its tunables at boot,
  but that includes USB autosuspend, which bites input devices and BT dongles
  — prefer cherry-picking what it suggests.
  [AGENT 2026-09-26] 60 s snapshot on hermes (`powertop --time=60 --html`),
  desktop idle-ish with zen + ghostty open. No watt estimates (powertop wants
  407 battery-only calibration runs first) — hence the planned logger.
  - CPU is not the problem: package C3 residency 93.7%. Wakeups are led by
    the tick (244/s), zen-beta (~250/s across processes), and the touchpad's
    I²C controller (`AMDI0010:03` 88/s + `PIXA3854` 16/s, likely input during
    the sample). `commit_work` at 729 ms/s is powertop counting a kworker
    that sleeps on vblank; the real signal is 13.8 display commits/s at
    "idle" — matters once PSR is back on (item above).
  - Suggested tunables, sorted: wifi `power_save` → wifi item above.
    `nmi_watchdog=1` → `boot.kernelParams = [ "nmi_watchdog=0" ]`, cheap,
    `[auto]`. PCI runtime PM is `on` (disabled) for 27 devices incl. iGPU,
    wifi, NVMe → runtime-togglable, so an A/B for the logger, not a guess.
    Skip: keyboard-module USB autosuspend (the input-device bite above);
    `snd_hda_intel.power_save` (already on, 10 s); `dirty_writeback` 5→15 s
    (negligible on NVMe). Device wakeups are already all disabled.
  - `mpvpaper` ran on hermes with no `~/wallpaper/current` to play. Now gated
    on `host.theme.wallpaper` (decisions/wallpaper-per-host.md); hermes has none.
  [AGENT 2026-09-30] The logger exists: `common/modules/power-log` (hermes
  only). A/B a setting with `power-log mark <label>` … `power-log mark end`,
  read with `power-report --by mark|gen|context`. Per-app attribution needs
  apps in their own scope: sway's menu and browser launch via `app-scope`;
  mpvpaper and wl-gammarelay-rs are user services.

- [ ] **deploy hand-over (hermes)** `[auto]`
  [AGENT 2026-09-30] Switched: `/run/current-system` is the `main` build at
  `23bdb91`. Live: `HibernateMode=shutdown` + `HibernateDelaySec=1h` in
  `/etc/systemd/sleep.conf`, `hibernate-console.service`, the lid script ends
  in `suspend-then-hibernate`, power-log's state carries `kind`,
  `wl-gammarelay.service` owns `rs.wl-gammarelay`. Left: the pre-switch
  mpvpaper (exec'd 18:18) still runs → `pkill mpvpaper`; zen is still in
  `session-1.scope` → relaunch it from the menu (or re-login). Verify:
  `pgrep -x mpvpaper` empty, `cat /proc/$(pgrep -o zen)/cgroup` shows an
  `app-…zen….scope`.

- [ ] **hestia: switch + hand-over** `[manual]`
  The sway changes (per-app scopes, mpvpaper + wl-gammarelay as user
  services, no `exec swaync`) land on hestia's next switch. Then
  `pkill mpvpaper; pkill -f 'wl-gammarelay-rs run'; systemctl --user restart
  wl-gammarelay mpvpaper` (or re-login), else two wallpapers run until the
  next login. Verify: `systemctl --user is-active mpvpaper wl-gammarelay`,
  `pgrep -c mpvpaper` = 1.

- [ ] **battery A/B session** `[manual]` ~1.5–2 h unplugged
  One sitting, brightness and profile fixed, 10–15 min per state, each
  bracketed `power-log mark <label>` … `power-log mark end`: ABM
  (`panel_power_savings` 0 vs 1–3), bluetooth blocked, wifi `power_save on`,
  PCI runtime PM `auto` (the 27 devices above). `power-report --by mark`
  decides the ABM, bluetooth, wifi and runtime-PM items.

- [ ] **baseline + review** `[manual]` after ~1 week
  A few hours of ordinary battery use (≥ 30 min per context bucket) and one
  multi-hour suspend on battery, then `power-report`; rule on the items above
  in `decisions/` and close them here.

- [ ] **no screen locker** `[USER]` to decide
  Nothing locks the session (no swayidle/swaylock), so resume from a lid-close
  suspend lands on an unlocked desktop. Candidate: swayidle `before-sleep` → swaylock, with
  fingerprint unlock via fprintd.

- [ ] **power-log: the suspend→hibernate leg is unlogged** `[auto]` dormant
  `powerDownCommands`/`resumeCommands` fire once per
  `suspend-then-hibernate`, so its suspend and hibernate legs land in one
  `power-report` average. [USER 2026-10-03] Nothing runs
  `suspend-then-hibernate` automatically any more, so this only bites a manual
  one. Fix if it comes back: a `/etc/systemd/system-sleep` hook sampling when
  `SYSTEMD_SLEEP_ACTION` is `hibernate` (new `kind`), paired in the report.

- [x] **hibernate on AC too?** `[USER]` moot 2026-10-03
  `HibernateDelaySec` is unset and nothing hibernates automatically
  (decisions/hibernate-swapfile.md), so `HibernateOnACPower` has nothing to
  gate. Verify after the next switch: `grep -i hibernate
  /etc/systemd/sleep.conf` shows only `HibernateMode`.

## Performance & build

- [ ] **per-host `max-jobs` / `cores`** `[auto]` settings / `[manual]` faster
  Neither is set anywhere, so both take nix's defaults. `max-jobs` is how many
  derivations build concurrently; `cores` is `NIX_BUILD_CORES`, the `-j`
  *inside* one build. Their product can oversubscribe the CPU, so tune per
  host (hermes 16c, olympus 8c EPYC). Natural home is a
  `host.build.{maxJobs,cores}` pair on the struct rather than per-host
  literals.

- [ ] **build in RAM where memory allows** `[auto]`
  `boot.tmp.useTmpfs = true` puts `/tmp` (nix's build dir) on tmpfs → faster
  build IO, no SSD wear. Caveat: a big build can OOM, so **not** on the
  RAM-limited olympus VPS. Gate it on the host struct, not a per-host line.
  Verify: `findmnt /tmp` after a switch.

- [ ] **inputs that do not follow nixpkgs** `[auto]`
  `nixvim` and `zen-browser` deliberately do not follow `nixpkgs-unstable`
  (see the prose note in `flake.nix`; zen-browser historically needed `libgbm`
  from unstable). Each unfollowed input pulls a second nixpkgs into the lock —
  duplicate evals and cache misses. Since the flake *is* on unstable,
  re-testing the `follows` for both is cheap. Verify: `nix flake metadata`
  shows how many nixpkgs are in the lock; `nix flake check` proves it builds.

- [ ] **hestia: drop nvidia from the initrd** `[auto]` sizes / `[manual]` flicker
  `hestia/configuration.nix` forces the proprietary driver into the initrd for
  early KMS. The 595 module embeds GSP firmware → `nvidia.ko.xz` is 82M
  compressed, every generation's initrd ~199M; the 510M ESP then fits ~2
  generations, which is why `host.keepGenerations` is pinned to `2` on hestia
  against the struct default of 10 — otherwise the systemd-boot install fails
  with "No space left on device". Removing the line loads the driver in stage
  2 instead: initrd ~30M, ~15 generations fit, `keepGenerations` can go back
  up. Trade-off: one console mode-switch flicker during boot, cosmetic here
  (no encrypted root needing an early graphical prompt). Verify: initrd size
  and `du /boot/efi`.

## Code hygiene

Swept 2026-09-07 — everything `[auto]`-fixable landed as small commits (see
*Closed*); what remains survived the sweep.

- [ ] **`"dk"` / `/home/dk` hardcoded** in ~10 spots `[auto]`
  (`common.nix`, `home.nix`, `samba`, `calendar`, `nextcloud-sync`, `sway`).
  Acceptable for a single-user fleet, but there is no shared constant;
  `host.user` would be the obvious one, and it is what the wallpaper/logs
  paths in sway would consume too.

- [ ] **fish shadows real binaries** — `cat`→`bat` and `ls`→`eza`
  (`home-manager/modules/fish/default.nix`) are *functions*, so they shadow
  the binaries in every interactive shell, including in scripts sourced from
  one. Every fix changes daily UX (abbrs expand visibly, `command` guards
  complicate the bodies). [USER to rule: keep as-is, or which fix]

- [ ] **`udiskie.tray = "auto"; # FIXME does not show`** `[manual]`
  (`desktop/default.nix:74`) — an unresolved FIXME shipped as config. `"auto"`
  hides the icon when nothing is mounted; if the intent is always-visible it
  wants `"always"`, and if the tray itself is missing it wants a
  status-notifier host in the bar.

---

## Closed

Pre-split history, kept so a re-read does not re-propose it. New closures
check off in place above instead.

- [x] **code-hygiene sweep** — 2026-09-07, `6b403f5..bf32d81`, `nix flake
  check` green throughout. Commented-out code deleted (tmux/zellij imports,
  pactl keybinds, dvorak variant, ghostty leftovers, the 25.05 flake input) or
  turned into prose (sway's nvidia env fallbacks, the unfollowed-inputs note
  in `flake.nix`); `# lutris` resolved by installing lutris on hestia; unused
  module args dropped; `programs.i3status.enable` dropped; `home.stateVersion`
  divergence commented; fish `l`/`ll` dedup and a multi-arg-safe `mkcd`;
  `hardware.enableAllFirmware` dropped on hermes (redistributable set already
  on via nixos-hardware; the delta was only broadcom/b43/facetimehd/xone
  blobs); hestia's misplaced `vulkan-tools` removed; trailing whitespace gone.
  Two audit claims were overturned and became decisions:
  [hestia-dns-mkforce](decisions/hestia-dns-mkforce.md),
  [sway-checkconfig](decisions/sway-checkconfig.md).
- [x] **keyboard layout single-sourced** — 2026-09-07, `9124fc1` + `5ac03db`.
  `host.keyboard.{layout,variant,options}` holds sway's comma lists;
  console/XWayland and `home.keyboard` derive the first entry, so the extra
  layouts (and dvorak) exist only inside sway. hestia overrides to `us,gb,de`
  / `dvorak,,`: dvorak active once sway starts, console plain us.
- [x] **`allowUnfree` narrowed** — 2026-09-07, `a1e5b4a` + `5e34684`. The
  global `true` is now an `allowUnfreePredicate` listing the nine names
  actually consulted (traced with a temporary `builtins.trace` predicate
  across all three hosts' evals): nvidia-x11 / nvidia-kernel-modules /
  nvidia-settings, steam / steam-unwrapped / steamcmd, unrar, claude-code,
  corefonts. nixvim's own nixpkgs instance is narrowed to `barbar.nvim` (JSON
  license).
- [x] **sway execs wrote to a directory nothing creates** —
  `wl-gammarelay-rs`'s `2>> /home/dk/logs/...` redirect is gone; nothing
  declarative ever created `/home/dk/logs`, so on a host where it is absent
  the exec fails and the `Ctrl/Shift+XF86MonBrightness*` bindings die with it.
  stderr now lands in the sway log like every other exec.
- [x] **backup verification & alerting** (was priority 1) — done 2026-08-31.
  `restic-check.service` + weekly timer (`Persistent`, 30 min jitter, idle
  I/O) runs on the repository owner and fails on either way a backup lies:
  `restic check --read-data-subset=10%` for rot (deliberately *not*
  `--with-cache` — trusting the local metadata cache is what would hide a
  damaged index; the whole repo is re-read over ~10 runs), and a snapshot-age
  test for abandonment, since a repo nothing writes to any more passes `check`
  forever. Every backup unit carries the module's `alertHook`: a failure runs
  `backup-alert@%n.service` (journal + critical desktop notification + a
  stamp under `/var/lib/backup-alerts`) and the unit's next success clears
  the stamp; a `custom` block in `sway/i3status-rust.nix` shows standing
  failures and middle-clicks into the failing unit's journal. No off switch.
  `restic backup`/`forget` gained `--retry-lock=30m`. Verified: both
  freshness branches against a scratch repo, the notification path on
  hestia's session. *Remaining follow-up: the repo is still a single copy —
  see Reliability.*
- [x] **`host.backup` was configuring the module** — the struct is down to
  `backup.pull = [ "mail" ]` (non-empty ⇒ this host owns the repository).
  Repository path, cache dir, retention, check schedule, alert directory and
  each source's snapshot flags/max age live in `common/modules/backup`,
  exported as the `backupRepo` module arg. `backup.serve` is gone: the serving
  end keys on `services.stalwart.enable`. The channel's verbs are
  `stalwart-export` / `stalwart-import` (`<service>-<verb>`) — a wire protocol
  between the hosts, so **switch olympus before hestia**.
- [x] **backup for olympus** (was priority 1) — `common/modules/backup` owns
  the restic repo on hestia and `common/modules/mail-backup` pulls the
  stalwart store into it over a forced-command ssh channel, with
  `mail-restore` for the way back.
- [x] **`nixos-hardware`'s `framework-16-7040-amd`** — adopted (`flake.nix:101`).
- [x] **`services.power-profiles-daemon`** — enabled (via that module) *and*
  driven: `sway/i3status-rust.nix` reconciles the profile across AC and lid
  transitions and remembers a manual override.
- [x] **hestia sway crashing via libseat** — no longer reported.
- [x] **`chargeLimit` polling every second** — now `interval = 60`
  (`i3status-rust/blocks/charge-limit.nix:31`).
- [x] **`powerProfiles` polling every second** — now signal-driven: the block
  subscribes with `signal` and `power-profile-reconcile` raises SIGRTMIN+4
  after it changes the profile; the click repaints itself via `sync` +
  `update`. `interval = 60` stays only as a backstop for a bare
  `powerprofilesctl set`. The `cpu` block's `interval = 1` is a genuine meter
  and stays.
- [x] **setuid `framework_tool`** — replaced by `common/modules/charge-limit`,
  a udev rule that group-owns the battery's `charge_control_end_threshold`.
- [x] **cert-expiry alerting** (was priority 1) — superseded by the real fix,
  live since 2026-08-30: `common/modules/acme` renews the wildcard with lego
  over dns-01, gated by `host.tls.acme` (true on olympus). `*.dklaassen.de` +
  apex, served by every vhost and by stalwart's SMTP/IMAP, which the cert's
  `reloadServices` restarts on renewal.
  `systemctl status acme-order-renew-dklaassen.de.service` is the health
  check. The CA is Let's Encrypt, not IONOS: their endpoint is DV-only and
  issues solely against a purchased, unassigned certificate — the module
  header records both refusal strings and the single-use EAB behaviour so it
  is not retried. The IONOS API key remains as the *zone* credential lego
  needs for the challenge TXT. *Open follow-up: `ssl-fullchain.age` /
  `ssl-key.age` are dead weight kept only as the `host.tls.acme = false`
  rollback; drop from `secrets.nix` and `common/modules/nginx` once a renewal
  has run unattended.*
- [x] **`documentation.nixos.enable = false` on olympus** — dropped from the
  list.
