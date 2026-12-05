{
  pkgs,
  host,
  wrapIcon,
  agoraWatch,
  ...
}:

# Charge limit via the kernel's power_supply attribute, not framework_tool --
# that tool needs root for SMBIOS platform detection even to read (see
# common/modules/charge-limit). The read is world-readable; the write works
# because that module hands the attribute to the charge-limit group.
# An empty read means the attribute is absent (no such battery, or the module
# is off), not "0%", so both the block and the toggle bail rather than
# comparing an empty string against 60.
#
# With agora the block reads `agora watch` and the click is agora's toggle
# (between `[charge-limit] low` in ~/.config/agora/widgets.toml and 100); a
# missing attribute is a null limit there.

let
  icon = wrapIcon "󱞜";
  attr = "/sys/class/power_supply/*/charge_control_end_threshold";

  get = pkgs.writeShellScript "charge-limit-get" ''
    cat ${attr} 2>/dev/null | head -1
  '';

  toggle = pkgs.writeShellScript "charge-limit-toggle" ''
    current=$(${get})
    [ -n "$current" ] || exit 1
    if [ "$current" -le 60 ]; then target=100; else target=60; fi
    for f in ${attr}; do
      [ -w "$f" ] || exit 1
      echo "$target" > "$f"
    done
  '';
in
if host.capabilities.agora then
  agoraWatch "charge-limit" ''
    ${builtins.toJSON icon} as $icon
    | if .current and .value.limit != null then
        { text: "\($icon) \(.value.limit)",
          state: (if .value.limit <= .value.low then "Good" else "Warning" end) }
      else
        { text: "\($icon) ?", state: "Critical" }
      end
  ''
  // {
    click = [
      {
        button = "left";
        cmd = "agora run charge-limit.toggle";
      }
    ];
  }
else
  {
    block = "custom";
    shell = "sh";
    interval = 60;
    json = true;
    command = ''
      LIMIT=$(${get})
      if [ -z "$LIMIT" ]; then
        printf '{"text": "%s ?", "state": "Critical"}' "${icon}"
      else
        STATE=$([ "$LIMIT" -le 60 ] && echo "Good" || echo "Warning")
        printf '{"text": "%s %s", "state": "%s"}' "${icon}" "$LIMIT" "$STATE"
      fi
    '';
    click = [
      {
        button = "left";
        cmd = "${toggle}";
        # both default false: without them the block would re-read before
        # the write landed, and then not refresh until the next interval
        sync = true;
        update = true;
      }
    ];
  }
