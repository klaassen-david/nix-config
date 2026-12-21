{ host, inputs, ... }:

# agora, the full-screen sway overlay from ~/code/agora (flake input `agora`),
# on hosts with host.capabilities.agora. agora's own home-manager module
# installs the package and runs the user unit agora.service.
#
# No config from here: agora reads ~/.config/agora/*.toml, kept by hand for
# now (agora Q228 of 2026-12-05), so a change to agora's behaviour needs no
# change here. Starting files per host are in agora's repo under
# examples/hosts/<host>/. `[quick]` in agora.toml must name the two chords
# ../sway binds.
#
# Manual, not done by a switch:
# - a new agora version is a push to olympus:~/code/agora, then
#   `nix flake update agora`;
# - a hand-copied ~/.config/systemd/user/agora.service sits where home-manager
#   links the generated unit: remove it before the first switch.

{
  imports = [ inputs.agora.homeManagerModules.default ];

  programs.agora.enable = host.capabilities.agora;
  # agora owns org.freedesktop.Notifications: popups, the center, mutes and
  # the restart button on a failed unit's note (decisions/agora.md).
  # ../sway turns swaync off on the same condition.
  programs.agora.notifications.enable = host.capabilities.agora;
}
