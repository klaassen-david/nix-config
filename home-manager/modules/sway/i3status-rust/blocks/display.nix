{ wrapIcon, agoraWatch, ... }:

# The colour temperature and the software brightness agora sets (agora arc 4),
# only where agora runs. The glyph alone while both are neutral (6500 K, 100 %),
# else each value that is not, in Info; Warning while the compositor refuses an
# output's gamma to agora. Left click: `display.reset` (6500 K, 100 %, the
# backlight to `[display] reset_backlight`, 0 %). Middle click: agora's display
# panel, as the VPN block's.

agoraWatch "display" ''
  ${builtins.toJSON (wrapIcon "󰃟")} as $icon
  | if .current then
      .value as $v
      | ([ (if $v.temperature != 6500 then "\($v.temperature) K" else empty end),
           (if $v.brightness != 1 then "\($v.brightness * 100 | round) %" else empty end) ]
         | join(" ")) as $t
      | { text: ([$icon, $t] | map(select(. != "")) | join(" ")),
          state: (if ($v.refused | length) > 0 then "Warning"
                  elif $t != "" then "Info" else "Idle" end) }
    else
      { text: "\($icon) ?", state: "Critical" }
    end
''
// {
  click = [
    {
      button = "left";
      cmd = "agora run display.reset";
    }
    {
      button = "middle";
      cmd = "agora show --panel display";
    }
  ];
}
