# ghostty-startup: warm instance, D-Bus windows, icon caches, Adwaita icons

**Ruling** [USER 2026-12-07]: all measured speed-ups go in.
- `gtk.iconCache.enable = true` on the desktop hosts (`common/desktop.nix`).
- ghostty runs as home-manager's `app-com.mitchellh.ghostty.service`, from
  `graphical-session.target` on, and stays up after its last window
  (`home-manager/modules/ghostty`).
- New windows go to it over D-Bus via `ghostty-window`: Mod1+Return, the
  i3status blocks, the yazi and nvim desktop entries. claude.nvim keeps
  `ghostty -e`, because it passes its environment to the terminal.
- Icons are Adwaita instead of Breeze (amends `theming-stylix`).

**Measured** [AGENT 2026-12-07] on hermes, headless sway, launch until the
child process starts, medians:

| path | before | after |
|---|---|---|
| cold `ghostty -e` (own instance) | 335 ms | 235 ms with icon caches, about 185 ms with Adwaita too |
| new window, `ghostty` client | 140 ms | 68 ms via D-Bus `new-window` |
| `-e` window | 335 ms | 72 ms via D-Bus `new-window-command` |

- Without `icon-theme.cache`, GTK stats about 16,000 paths in hicolor and
  breeze(-dark). Even with caches, indexing Breeze takes about a third of start-up CPU.
- The `ghostty` client spends 80 ms in GTK init only to forward the request.
- What remains of a cold start (about 170 ms) is libadwaita CSS, EGL/Mesa init
  and LLVM relocations, out of reach of configuration.

**Rejected**:
- `linux-cgroup = never` (−28 ms per window): the per-surface scopes are what
  keep an OOM kill to one surface (`oom.conf` in the ghostty module).
- `quit-after-last-window-closed = false` in the config file: it would also
  keep every separate `ghostty -e` process alive with no window. It sits on the
  service's ExecStart only.
- Importing the whole sway environment into the user manager (`--all`): it
  changes every user service. The service starts through `bash -l` instead, and
  only sway's own session variables are imported.

*Revisit if*: ghostty gets a light CLI client for an existing instance (an
`+new-window` action on GTK), or GTK stops indexing the full icon theme at start.
