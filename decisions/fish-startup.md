# fish-startup: babelfish and build-time init scripts

**Ruling** [USER 2026-12-07]: fish starts without runtime helpers where a
build-time file does the same.
- `programs.fish.useBabelfish = true` fleet-wide (`common/base.nix`).
- starship, zoxide and nix-your-shell init are generated at build time and
  sourced (`home-manager/modules/fish`); their home-manager fish integrations
  are off.

**Measured** [AGENT 2026-12-07] on hermes, hyperfine means:
- Interactive `fish -i -c exit`: 62 ms. The NixOS `fenv` blocks cost 34 ms,
  although all three `/etc/fish/foreign-env/*` files were empty. bash itself
  starts in 1.9 ms; the cost is fenv diffing about 160 variables in fish script.
- `fish -c true`: 22.4 ms, 5.4 ms without fenv. Every tool that runs
  `$SHELL -c` pays this.
- The three `<tool> init fish | source` lines: 12.0 ms, 4.8 ms as sourced files.
- Not changed: ~~`fish_vi_key_bindings` (7 ms, the cost of vi mode)~~ and fish's
  own theme setup (3 ms). The starship prompt takes 3.2 ms per command.
- Amended [USER 2026-12-07]: vi mode is off, fish uses its default key bindings.

*Revisit if*: nixpkgs makes babelfish the default, or home-manager generates
these init files itself.
