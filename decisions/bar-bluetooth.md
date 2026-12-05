# bar-bluetooth: the bar's bluetooth block shows the adapter

**Ruling** [USER 2026-12-05]: the bluetooth block of i3status-rs shows the
adapter's power, not a device. The user answered "rec" (the adapter) to agora
Q218, part 2.

**Why**: the block followed the device `00:1B:66:27:65:39`, which hermes's
BlueZ does not know, so it always showed the bare glyph, and its right click
(adapter power) changed nothing visible. i3status-rs's own `bluetooth` block
needs a device (`mac` is required), so the block is a `custom` one over
`bluetoothctl show`'s `Powered:`, every 60 s and at once after its right
click. agora's `watch` has no bluetooth widget, so hosts with agora use the
same block.

**Side effect**: a switch from elsewhere (blueman, agora's panel) shows up to
60 s late.

**Rejected**: a persistent `dbus-monitor` pipe: i3status-rs's in-place restart
(USR2) leaves such a pipe running (agora Q303).

*Revisit if*: agora's `watch` gets a bluetooth widget (then the block reads
it, as the charge-limit, power-profile and VPN blocks do).
