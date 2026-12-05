{
  pkgs,
  styledIcon,
  wrapIcon,
  colorOn,
  colorOff,
  ...
}:

# The adapter's power (decisions/bar-bluetooth.md): accent glyph = on,
# struck-through white = off, "?" when bluetoothd does not answer. The 60 s
# interval is a backstop for a switch from elsewhere (blueman, agora); the
# right click repaints at once. agora's `watch` has no bluetooth, so hosts with
# agora read the adapter here too.

let
  glyph = "󰂯";
  on = styledIcon { color = colorOn; } glyph;
  off = styledIcon {
    color = colorOff;
    strike = true;
  } glyph;
  # bluetoothctl waits for bluetoothd without end when it is not on the bus
  powered = pkgs.writeShellScript "bluetooth-powered" ''
    ${pkgs.coreutils}/bin/timeout 5 ${pkgs.bluez}/bin/bluetoothctl show \
      | ${pkgs.gnused}/bin/sed -n 's/^[[:space:]]*Powered: //p'
  '';
in
{
  block = "custom";
  shell = "sh";
  interval = 60;
  json = true;
  # both Idle: the pango foreground is the only colour, as in ./ssh-server.nix
  command = ''
    case $(${powered}) in
      yes) printf '{"text": "%s", "state": "Idle"}' "${on}" ;;
      no) printf '{"text": "%s", "state": "Idle"}' "${off}" ;;
      *) printf '{"text": "%s ?", "state": "Critical"}' "${wrapIcon glyph}" ;;
    esac
  '';
  click = [
    {
      button = "right";
      cmd = ''
        case "$(${powered})" in
          yes) ${pkgs.bluez}/bin/bluetoothctl power off ;;
          no) ${pkgs.bluez}/bin/bluetoothctl power on ;;
        esac
      '';
      # both default false: without them the block would re-read before the
      # switch landed, and then not until the next interval
      sync = true;
      update = true;
    }
    {
      button = "middle";
      cmd = "blueman-manager";
    }
  ];
}
