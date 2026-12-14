# Stalwart major version

**Ruling** [USER 2026-12-14]: olympus stays on `pkgs.stalwart` (the 0.15.5
pin) with no stalwart work until NixOS/nixpkgs#552103 ("nixos/stalwart: update
module for 0.16/1.0+") is merged.

**State at the ruling** (nixpkgs-unstable `a349d4b`): `stalwart_0_16` (0.16.27),
`stalwart_1` (1.2.4) and `stalwart-migrate` (1.1.0, data from 0.16.27 to v1
and back) are packaged, but `services.stalwart` still writes a `config.toml`,
which 0.16 and later do not read. The path is 0.15.5 to 0.16.27, then
`stalwart-migrate` to 1.x.

**At migration**: `common/modules/stalwart` moves to the new provisioning model,
and `common/modules/mail-backup`'s store-only TOML and `--export`/`--import`
verbs must be re-checked (wire protocol: switch olympus before hestia).

**Revisit if**: #552103 merges, or a 0.15 security issue gets no fix in nixpkgs.
