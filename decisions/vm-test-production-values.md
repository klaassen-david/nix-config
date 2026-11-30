# vm-test-production-values: VM tests run the production timers

**Ruling** [USER 2026-11-30]: the VM tests (`checks.vpn` and the like) use the
production values of the modules they test. A test does not override intervals,
timeouts or retry counts to run faster. A slow test is fixed by changing the
production value, with the system's behaviour ranked above test time.

**Why**: a test with its own timing proves the module works at timing that no
host runs.

**Rejected**: test-only overrides of the egress watcher's probe interval and of
WireGuard keepalives (the first proposal for the >400 s `checks.vpn` run).

**First applied** [AGENT 2026-11-30]: the egress watcher probes every 5 s (was
15 s) and retries a lost probe after 1 s, and the hub restores the spokes'
endpoints after a mesh restart (`vpn-hub-endpoints`). `checks.vpn` went from
592 s to 244 s.

*Revisit if*: a production value cannot get shorter without hurting a host, and
the test time it costs becomes a real obstacle.
