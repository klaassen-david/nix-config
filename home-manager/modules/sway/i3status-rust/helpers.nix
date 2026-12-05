{
  pkgs,
  lib,
  colors, # config.lib.stylix.colors.withHashtag
  agora, # config.programs.agora.package, read by agoraWatch only
}:

# Shared vocabulary for ./blocks/*: the pango wrapper every icon goes through,
# the on/off colours, the unit viewer the service blocks middle-click into, and
# the agora-fed block. ./default.nix splats this into every block's arguments,
# so a block file names only what it uses (`{ wrapIcon, ... }:`).

rec {
  defaultIconSize = 1024 * 11;

  # swaybar renders every block as pango markup (i3status-rs sets
  # "markup":"pango" on each one unconditionally), so span attributes buy more
  # than the size bump: `foreground` overrides the theme's state colour for this
  # run of text, and `strikethrough` draws a line through the glyph. Both are
  # honoured by the bar's font.
  styledIcon =
    {
      color ? null,
      strike ? false,
    }:
    icon:
    "<span size='${toString defaultIconSize}'"
    + lib.optionalString (color != null) " foreground='${color}'"
    + lib.optionalString strike " strikethrough='true'"
    + ">${icon}</span>";

  wrapIcon = styledIcon { };

  # on/off colours for the service blocks, from the stylix palette: the accent
  # for on, the bar's statusline colour (../kanshi.nix) for off
  colorOn = colors.base0D;
  colorOff = colors.base05;

  # Middle-click target for the service blocks: a live, read-only
  # `systemctl status <unit>` in neovim. See ../unit-status-view.nix.
  unitStatusView = pkgs.callPackage ../unit-status-view.nix { };

  # A block fed by `agora watch <widget>` on hosts with agora (../../agora):
  # one JSON line at start and one per change, which the jq program `mapping`
  # turns into the bar's {text, state}. Nothing polls. Not current (no daemon,
  # a failed or stale source): `.current` is false and `.value` is absent.
  # agora starts jq after `--` itself and ends it when the bar's pipe closes;
  # behind a shell pipe each in-place restart of the bar (USR2 on a config
  # change) left a watch and a jq running. Store paths: a new agora changes
  # the bar's config, so the blocks restart with it.
  agoraWatch = widget: mapping: {
    block = "custom";
    persistent = true;
    json = true;
    shell = "sh"; # i3status-rs runs the command with $SHELL, fish here
    command = "${lib.getExe agora} watch ${widget} -- ${lib.getExe pkgs.jq} --unbuffered -c -f ${pkgs.writeText "agora-${widget}.jq" mapping}";
  };
}
