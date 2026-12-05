{
  host,
  wrapIcon,
  agoraWatch,
  ...
}:

# current VPN exit (common/modules/wireguard: `vpn status`): direct, olympus,
# another host or tukl, plus `+home` / `!down`. The JSON line carries the
# state, so a dead exit or an inconsistent routing state turns the block red.
#
# With agora the block reads `agora watch`, whose `text` is `vpn status
# --json`'s; agora follows the units and routes, so the 5 s poll goes. The
# middle click opens agora's VPN panel in place of the terminal (agora Q318).

let
  format = " ${wrapIcon "󰖂"} $text ";
  status = {
    button = "middle";
    cmd = "ghostty-window sh -c 'vpn status; read -r _'";
  };
in
if host.capabilities.agora then
  agoraWatch "vpn" ''
    if .current then
      { text: .value.text,
        state: (if .value.state == "direct" then "Idle"
                elif .value.state == "switching"
                  or (.value.state == "exit" and (.value.down | not)) then "Info"
                else "Critical" end) }
    else
      { text: "?", state: "Critical" }
    end
  ''
  // {
    inherit format;
    click = [
      {
        button = "middle";
        cmd = "agora show --panel vpn";
      }
    ];
  }
else
  {
    block = "custom";
    interval = 5;
    json = true;
    command = ''vpn status --json 2>/dev/null || echo '{"text":"?","state":"Critical"}' '';
    inherit format;
    click = [ status ];
  }
