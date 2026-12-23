# agora: the overlay on the desktops [USER 2026-12-05]

**Ruling** [USER 2026-12-05, amends 2026-12-04]: agora (`~/code/agora`, a
full-screen overlay for sway) is installed by its own home-manager module
(`home-manager/modules/agora`) where `host.capabilities.agora` is on, by
default on every desktop host (hermes and hestia, agora Q347). Never on
headless hosts (an assertion). The
module installs the package and the user unit and writes no config. agora
reads `~/.config/agora/*.toml`, kept by hand for now: "do not use the module's
config yet, as I do not want to have to change the nix-config for changes to
agora's behavior yet" (agora Q228). The rulings behind it are agora's (Q20,
Q228, Q278, Q286, Q294, Q315, Q318 in its `docs/questions.md`). The user
ruled "apply" for this series (agora Q315). This file holds nix-config's part.

**Input**: `git+ssh://dk@dklaassen.de/home/dk/code/agora`, the mirror on
olympus that agora Q20 names as `git+ssh://olympus/~/code/agora`. Spelled like
`trainer` (`decisions/trainer.md`) because `sudo nixos-rebuild` evaluates as
root: root resolves `dklaassen.de` and has dk's key for it through
`common/common.nix`, while `olympus` is only an alias in dk's own ssh config,
and only while the mesh is up. Follows `nixpkgs-unstable` and `home-manager`.
The user chose this spelling over agora Q20's (agora Q294).

**Config on disk**: the starting files per host are in agora's repo under
`examples/hosts/<host>/`: what the module of 2026-12-04 (below) would have
written from the host struct. They are copied once into `~/.config/agora/`, and `agora
check-config` checks the copy. A later change of the host struct (an exit, a
capability, `chargeLimitPercent`) does not reach the copy: edit it by hand.

**Bar**: the charge-limit, power-profile and VPN blocks are `persistent`
blocks over `agora watch W -- jq …` (one JSON line per change, agora Q268,
Q303), and their clicks run `agora run`. The VPN block's middle click opens
agora's VPN panel (`agora show --panel vpn`, agora Q318) in place of a
terminal with `vpn status`. jq maps the line to the bar's glyphs
and states (agora Q269, Q298). agora starts jq itself and ends it when the
bar's pipe closes, so an in-place restart of i3status-rs (USR2 on a config
change) leaves nothing running. Nothing polls, and the reconcile service no
longer signals the bar. Hosts without agora keep the old blocks. Rejected:
the bar's `custom_dbus` block and signal-driven re-reads (agora Q268);
`agora watch W | jq …`, which each restart of the bar left running (agora
Q303).

**Display block** (agora Q309 [USER 2026-12-04]: "agora should replace the
backend for the bar and provide default reset functionality"): where agora
runs, a block over `agora watch display` shows the colour temperature when it
is not 6500 K and the software brightness when it is not 100 %, the glyph
alone (Idle) while both are neutral, Warning while the compositor refuses an
output's gamma to agora. Its left click is `display.reset`: 6500 K, 100 % and
the backlight to `[display] reset_backlight`, 0 % (agora Q334 [USER
2026-12-06]: "default should set the backlight to 0%"; 100 % by the "yes" of
2026-12-05 before that). Its middle click opens
agora's display panel, as the VPN block's does. The backlight is not shown:
the brightness keys step it, and swayosd showed nothing for it before either.

**Chords**: `Mod1+m` opens agora (`agora toggle`), `Mod1+n` opens it at its
notification center (`agora toggle --panel notifications`, a second press hides it), `Mod1+Shift+n`
starts quick mode (agora Q496 [USER 2026-12-22]). In agora, `n` opens the
center too (agora Q478 [USER 2026-12-21]). Until 2026-12-21: `Mod1+m` opened
agora and `Mod1+n` stayed with swaync. On 2026-12-21 and 22 (`4b91c35`):
`Mod1+n` opened agora and `Mod1+m` was free.

**Notifications**: where agora runs it is the notification server
(`programs.agora.notifications.enable`, agora's arc 6, Q450 to Q491): popups,
the center, mutes by urgency and by remembered window, and a restart button
on a failed unit's note that asks through polkit (soteria). swaync, its key
and its package are only on a desktop without agora. `backup-alert@` sends no
`notify-send` of its own where agora runs: agora's health cell reads the
stamp and sends the note (agora Q483). At the switch that brings this:
`busctl --user status org.freedesktop.Notifications` must name agora's PID,
`systemctl --user restart kdeconnect` or a new
login (KDE Connect keeps the old server's capabilities for its process's
life), and `toggle_sway_key = "Mod1+m"` in `~/.config/agora/agora.toml`.

**sway** binds both chords as two literals in `home-manager/modules/sway`.
`[quick] toggle_sway_key` and `sway_key` in `~/.config/agora/agora.toml` must
name the same keys, by hand (agora Q286 asked for one value on both sides,
which needs the module's config). The four media keys run `agora run media.*`
(agora Q278). The volume keys stay with swayosd.

**Display keys** (agora Q309, Q310 b, Q311 b [USER 2026-12-04]; Q333, Q335
[USER 2026-12-05]): where agora runs, the brightness keys step the backlight
(`display.backlight-up|down`), Ctrl with them the colour temperature
(`display.warmer|cooler`), Shift with them the software brightness
(`display.dimmer|brighter`), and Mod4+p (laptop) runs `display.screen-off`,
which blanks every output until the next input as the swayidle script did and
hides the overlay first. One step is `[display] step` of each range, 5 % by
default ("relative steps should be 5% by default", agora Q333, 2026-12-05
22:30): 275 K (was 5000 K: twenty presses from 6500 K to 1000 K, was two),
0.05 of brightness (was 0.1), 5 % of the backlight (as brightnessctl's), down
to 0 % on that grid (agora Q371 [USER 2026-12-06]). agora
sets the gamma tables itself, so wl-gammarelay-rs (package and unit) is off
there: an output's table has one owner. The screen-off script with its
swayidle is then unused; swayidle has no other job in nix-config.

**hestia** [USER 2026-12-05]: "yes, agora should be the default for all"
(agora Q347). `host.capabilities.agora` defaults to on for the laptop and
tower roles, so hestia runs agora as hermes does; olympus and hephaestus have
no desktop. Its files in `examples/hosts/hestia/` keep `surfaces.hidden =
"keep"` for its Nvidia card (agora Q206) and turn off the widgets it lacks.

**playerctl**: where agora runs, `services.playerctld` and hermes's
`playerctl` package go. agora orders the players itself (agora Q274), and
playerctld moved the keys to a paused tab on a seek. Rejected: keeping
playerctld next to agora.

**Displays** (agora arc 4): where agora runs, kanshi is off, and so is the
`exec_always` that restarted it at a sway reload. agora's profiles arrange the
outputs at login, at a hotplug, at a lid event and after a reload (agora Q307
a, Q308 a [USER 2026-12-04]; Q328, Q329, Q331 [USER 2026-12-05]). The
profiles are kanshi.nix's four, kept by hand in `~/.config/agora/widgets.toml`
(starting files in agora's `examples/hosts/<host>/`), not written by the
module (agora Q228 [USER 2026-12-05]). kanshi.nix keeps them for hosts without
agora, so a changed profile is changed in both places. With no exact match
agora applies the profile that covers the most connected outputs, else it
enables every screen at its best mode, side by side. sway's lid `bindswitch`
stays: at a close, an open and a reload it and agora end in the same state
(agora's design, part 3). nwg-displays stays until agora's arrange panel is
approved: the panel is built, arranges one row, and its layout stays only when
kept within its countdown. A layout made with nwg-displays lasts until the
next hotplug, and `agora run display.save` keeps it as a profile.

**Rejected**: the module's config from the host struct (the 2026-12-04 ruling
below), and the module's `defaults/` folder under hand-kept files (agora
Q317 a): both tie agora's config to nix-config while agora's behaviour still
changes (agora Q228).

*Revisit if*: agora's arrange panel is approved (then nwg-displays goes where
agora runs), agora's behaviour has settled (then the module's config from the
host struct, below, comes back), or the agora repo gets a public remote (a
`github:` input).

## History

**Ruling** [USER 2026-12-04]: agora is installed by its own home-manager
module, which nix-config imports and feeds from the host struct. It is per
host, `host.capabilities.agora`: hermes first, hestia when the user says
(agora Q206: `surfaces.hidden = "keep"` on Nvidia, which the module derives
from `host.gpu`). The details the user left to the supervisor are marked so in
agora's `docs/questions.md` (Q295 to Q299, Q305, Q317).

**Config on disk**: the user wants the config loaded from disk, so a change
needs no home-manager change (agora Q228). The module writes its files into
one folder, linked as `~/.config/agora/defaults`. agora reads a file from
`~/.config/agora/` when it is there, else from `defaults/` (agora Q317). To
change a value without a switch, copy the file from `defaults/` into
`~/.config/agora/` and edit it there. That file replaces the module's file of
the same name whole, and `agora check-config` says so. Rejected (agora Q317):
no files from the module (the host's values typed by hand), and a merge key by
key.

**Chords**: both are set once in `home-manager/modules/agora`, as agora's
`[quick]` values, and sway binds them from there, so the two cannot differ
(agora Q286).

**Widgets**: agora has no hardware detection at run time, and a widget whose
source is missing shows as failed. So the module sets `show = "off"` from the
capabilities (battery, chargeLimit, bluetooth, sshServer) and, for the power
profile, from `services.power-profiles-daemon.enable` (no capability says it,
agora Q295). The network widget stays on every host: it shows wired links too
(agora Q296).

**Shared values**: `[charge-limit] low` is `host.chargeLimitPercent` (an
assertion holds it to agora's range, read from agora's schema), the power
profile's manual file is the one `power-profile-reconcile` reads, and `[vpn]
exits` is `vpn.targets`, the list `vpn egress` itself uses (agora Q299).

**Rejected**: hardware detection at run time (not built in agora, its Q289).

**hestia** (until agora Q347): `host.capabilities.agora` was off by default and
on for hermes only; hestia stayed off until the user said.

**Backup stamps** [USER 2026-12-06, agora Q365 (a)]: agora's health cell must
say how old the last real backup is, and reads nothing as root. The alert
stamp cannot say it: a run that only skips counts as a success and clears it
(orch-state on hermes failed for days in 2026-12 and the folder was empty). So
each backup job writes the time of a run that really saved, and restic-check
of a check that passed, to `/var/lib/backup-stamps/<unit>`
(`backupRepo.stamp`). agora's `[health.backup.<unit>]` names the file and the
largest age. Rejected: reading the system journal for restic's "snapshot
saved" lines, and the alert stamps alone.

**Polkit agent** [USER 2026-12-21, agora Q453 and Q470]: agora's restart
button for a failed unit asks through polkit, and the user wants hermes's
fingerprint reader to answer ("make sure the auth process here is can use
hermes's fingerprint sensor"). `/etc/pam.d/polkit-1` had `pam_fprintd`
already, but no agent ran in the sway session, so no prompt could appear for
a program without a terminal. `security.soteria.enable` in `common/desktop.nix`
adds one. Not checked yet: that soteria's prompt takes a finger. The user
tries `pkexec true` on hermes after the switch. Revisit if it does not:
another agent, or agora opens a terminal with `systemctl restart`.


**Branch** [USER 2026-12-23]: the patch branch `agora` is merged into `main`
(fast-forward to `b849ccb`). "no more work on agora, that goes onto main
now": the lock of the agora input and every agora change in this repo are
committed on `main` from here on.
