# bar-net-device: the bar's network block watches a fixed interface

**Ruling** [USER 2026-12-04]: the network block of i3status-rs watches one
interface per host, `host.network.device`: `wlp1s0` on hermes, `enp42s0` on
hestia (read from the machines on 2026-12-04). A host without a value keeps
the automatic pick. The user said "yes" to this fix (agora Q218).

**Why**: without `device`, the block takes the default route with the lowest
metric over all routing tables, every 2 s. An exit host carries the relay's
`default dev vpn-exit table 2300` (`modules/wireguard`), which has no metric
and so beats the wifi route (metric 600). hermes then showed the GRE link as
"Wired connection" while on wifi. With `device = "wlp1s0"` it showed the
signal and the SSID.

**Side effect**: hermes on a wired dock still shows its wifi.

**Rejected**: a metric on the relay's route. That route is VPN mechanics, and
the bar should not steer them.

*Revisit if*: a host changes its uplink often enough that a fixed interface
shows the wrong one, or i3status-rs learns to skip routes outside the main
table.
