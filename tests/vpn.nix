# VM test of the wireguard mesh (common/modules/wireguard) on a small fake
# internet. Topology, addressing and the test-only registry are below; add
# nodes to `nodes` and subtests to `testScript` as the design grows.
#
#   vlan 1 "internet" 203.0.113.0/24: internet .1 (+ 198.51.100.1/32 with a
#       web server echoing the client address), olympus .10 (hub, uplink eth1),
#       homerouter .20 (WAN side), hermes .30, phone .40 (wg-easy client)
#   vlan 2 "home" 192.168.178.0/24: homerouter .2 (NAT), hestia .32
{ pkgs, inputs }:

let
  inherit (pkgs) lib;

  # Throwaway keypairs, generated for this test only. Never used anywhere else.
  keys = {
    olympus = {
      private = "SBlkPsbmSNHabdcM+A0BmD8kZgn15G4E7PcmH31eN1U=";
      public = "0OeIxoPrEfum6h97Nm5Ia+9Wd6NTQKwSYv6oUpN5blU=";
    };
    hestia = {
      private = "WKYpQa1uaUP0lPTXsT6Z3tcSrZN2/U8bRRQ398yWK0w=";
      public = "gAVpZ+y9HY3lcx5sqke7kWy/blIdndibXZT1WyQJSjY=";
    };
    hermes = {
      private = "ADSmw32e6DfDiEIY1YkpR8N9sJY8T9d63ugCSNgycUs=";
      public = "dxcyErYkUyyxcXz0/iNnrSGwkCeZpVWmZB4IO0NeUy8=";
    };
    # olympus's wg0 (stands in for wg-easy) and the phone behind it
    wg0 = {
      private = "YArkoxRJvhzZVd/NikWOwfKPrGVxG6QsqyNOjuCkW3o=";
      public = "kBVlb7b+x1pmOapkLhYfrAEYCVrfzAfnzcTOku5vGCQ=";
    };
    phone = {
      private = "gOgzsSpI6t4e/zRuvcKKuQBpXo/ZV6/+OB1NiW/gPmE=";
      public = "7W/c7L+NAPHXcm0Sat6vpfcV1rhA/dMe3d2qcq/IKDc=";
    };
  };

  # Same octets/flags/lan as production, test keys, no tukl.
  registry = {
    olympus = {
      octet = 1;
      publicKey = keys.olympus.public;
      hub = true;
    };
    hestia = {
      octet = 2;
      publicKey = keys.hestia.public;
      exit = true;
      lan = "192.168.178.0/24";
    };
    hermes = {
      octet = 3;
      publicKey = keys.hermes.public;
      exit = true;
    };
  };

  # Stand-in for common/host.nix (which drags in home-manager).
  hostStub =
    { lib, ... }:
    {
      options.host = {
        hostName = lib.mkOption { type = lib.types.str; };
        role = lib.mkOption { type = lib.types.str; };
        userManagedUnits = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
      };
    };

  # A mesh member: wireguard module, test keys, static addressing.
  meshNode =
    name:
    {
      role,
      vlans,
      addresses,
      gateway ? null,
      extra ? { },
    }:
    {
      imports = [
        ../common/modules/wireguard
        inputs.agenix.nixosModules.default
        hostStub
        extra
      ];
      _module.args.secretsPath = ../secrets;

      host = {
        hostName = name;
        inherit role;
      };
      age.secrets = lib.mkForce { };
      vpn = {
        nodes = lib.mkForce registry;
        # a name, as in production: the peer needs DNS, a mesh egress sends DNS
        # through the peer
        endpoint = "hub.test:51820";
        uplink = "eth1";
        probe = "198.51.100.1";
        privateKeyFile = "/etc/vpn-test.key";
      };
      environment.systemPackages = [
        pkgs.conntrack-tools
        pkgs.nftables
        pkgs.tcpdump
      ];
      environment.etc."vpn-test.key" = {
        text = keys.${name}.private;
        mode = "0400";
      };

      # config.vpn is installed into ~dk/.ssh
      users.users.dk.isNormalUser = true;
      systemd.tmpfiles.rules = [ "d /home/dk/.ssh 0700 dk users -" ];

      virtualisation.vlans = vlans;
      networking.useDHCP = lib.mkForce false;
      # off-link, like a campus resolver: unreachable while the egress slot is closed
      networking.nameservers = [ "1.1.1.1" ];
      services.resolved.enable = true;
      networking.firewall.checkReversePath = role == "vps";
      networking.interfaces = lib.mapAttrs (_: addrs: {
        ipv4.addresses = lib.mkForce addrs;
        ipv6.addresses = lib.mkForce [ ];
      }) addresses;
      networking.defaultGateway = lib.mkIf (gateway != null) (
        lib.mkForce { inherit (gateway) address interface; }
      );
    };

  # common/modules/ssh-server on the desktop hosts, with its capability option
  # (the real one lives in common/host.nix)
  sshServer =
    { lib, ... }:
    {
      imports = [ ../common/modules/ssh-server ];
      config.environment.systemPackages = [ pkgs.netcat ];
      options.host.capabilities.sshServer = lib.mkOption {
        type = lib.types.bool;
        default = true;
      };
    };

  addr = address: prefixLength: { inherit address prefixLength; };

  # A bare TCP RST for a connection that does not exist: conntrack calls it
  # invalid, not new. Usage: rst.py <src> <dst>
  rawRst = pkgs.writeText "rst.py" ''
    import socket
    import struct
    import sys

    src, dst = sys.argv[1:3]
    s = socket.inet_aton(src)
    d = socket.inet_aton(dst)
    hdr = struct.pack("!HHLLBBHHH", 4444, 22, 1000, 0, 5 << 4, 0x04, 0, 0, 0)
    pseudo = s + d + struct.pack("!BBH", 0, socket.IPPROTO_TCP, len(hdr))
    data = pseudo + hdr
    total = sum(struct.unpack("!16H", data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    hdr = hdr[:16] + struct.pack("!H", ~total & 0xFFFF) + hdr[18:]
    sock = socket.socket(socket.AF_INET, socket.SOCK_RAW, socket.IPPROTO_TCP)
    sock.bind((src, 0))
    sock.sendto(hdr, (dst, 0))
  '';

  # wg-easy stand-in on olympus: plain wg0 plus the slice of its sqlite db that
  # vpn-phone reads.
  phone6 = "fdcc:ad94:bacf:61a4::cafe";
  wgEasyStandIn =
    { pkgs, ... }:
    {
      networking.wireguard.interfaces.wg0 = {
        ips = [
          "10.100.1.1/24"
          "${phone6}:1/112"
        ];
        listenPort = 51821;
        privateKey = keys.wg0.private;
        peers = [
          {
            publicKey = keys.phone.public;
            allowedIPs = [
              "10.100.1.2/32"
              "${phone6}:2/128"
            ];
          }
        ];
      };
      environment.systemPackages = [ pkgs.sqlite ];
      networking.nat.internalInterfaces = [ "wg0" ];
      networking.firewall.allowedUDPPorts = [ 51821 ];

      systemd.services.wg-easy-db = {
        wantedBy = [ "multi-user.target" ];
        before = [
          "vpn-hub-nft.service"
          "vpn-phones.service"
        ];
        path = [ pkgs.sqlite ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          mkdir -p /var/lib/wg-easy
          # WAL like wg-easy's own db
          sqlite3 /var/lib/wg-easy/wg-easy.db "
            PRAGMA journal_mode = wal;
            CREATE TABLE clients_table (public_key text, ipv4_address text, ipv6_address text,
                                        name text, enabled integer, interface_id text);
            INSERT INTO clients_table VALUES
              ('${keys.phone.public}', '10.100.1.2', '${phone6}:2', 'phone1', 1, 'wg0');
            CREATE TABLE hooks_table (id text, pre_up text, post_up text, pre_down text, post_down text);
            INSERT INTO hooks_table (id) VALUES ('wg0');"
        '';
      };
      # stands in for the container, to see the watcher restart it
      systemd.services.podman-wg-easy = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig.ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
      };
    };
in
pkgs.testers.runNixOSTest {
  name = "vpn";
  node.specialArgs = { inherit inputs; };

  nodes = {
    internet =
      { ... }:
      {
        environment.systemPackages = [
          pkgs.netcat
          pkgs.python3
        ];
        virtualisation.vlans = [ 1 ];
        networking.useDHCP = lib.mkForce false;
        networking.interfaces.eth1 = {
          ipv4.addresses = lib.mkForce [
            (addr "203.0.113.1" 24)
            (addr "198.51.100.1" 32)
            # the public resolvers (egressResolvers)
            (addr "1.1.1.1" 32)
            (addr "8.8.8.8" 32)
          ];
          ipv6.addresses = lib.mkForce [ ];
        };
        # answers with the address it sees the client at
        services.nginx = {
          enable = true;
          virtualHosts.default = {
            default = true;
            locations."/".return = ''200 "$remote_addr\n"'';
          };
        };
        services.dnsmasq = {
          enable = true;
          resolveLocalQueries = false;
          settings = {
            no-resolv = true;
            no-hosts = true;
            address = "/hub.test/203.0.113.10";
          };
        };
        networking.firewall.allowedTCPPorts = [
          53
          80
        ];
        networking.firewall.allowedUDPPorts = [ 53 ];
      };

    homerouter =
      { ... }:
      {
        environment.systemPackages = [ pkgs.netcat ];
        virtualisation.vlans = [
          1
          2
        ];
        networking.useDHCP = lib.mkForce false;
        networking.interfaces = {
          eth1 = {
            ipv4.addresses = lib.mkForce [ (addr "203.0.113.20" 24) ];
            ipv6.addresses = lib.mkForce [ ];
          };
          eth2 = {
            ipv4.addresses = lib.mkForce [ (addr "192.168.178.2" 24) ];
            ipv6.addresses = lib.mkForce [ ];
          };
        };
        networking.defaultGateway = lib.mkForce {
          address = "203.0.113.1";
          interface = "eth1";
        };
        networking.nat = {
          enable = true;
          externalInterface = "eth1";
          internalInterfaces = [ "eth2" ];
        };
      };

    olympus = meshNode "olympus" {
      role = "vps";
      vlans = [ 1 ];
      addresses.eth1 = [ (addr "203.0.113.10" 24) ];
      gateway = {
        address = "203.0.113.1";
        interface = "eth1";
      };
      extra = wgEasyStandIn;
    };

    hestia = meshNode "hestia" {
      role = "tower";
      vlans = [ 2 ];
      addresses.eth1 = [ (addr "192.168.178.32" 24) ];
      gateway = {
        address = "192.168.178.2";
        interface = "eth1";
      };
      extra = sshServer;
    };

    phone =
      { ... }:
      {
        virtualisation.vlans = [ 1 ];
        networking.useDHCP = lib.mkForce false;
        networking.interfaces.eth1 = {
          ipv4.addresses = lib.mkForce [ (addr "203.0.113.40" 24) ];
          ipv6.addresses = lib.mkForce [ ];
        };
        networking.defaultGateway = lib.mkForce {
          address = "203.0.113.1";
          interface = "eth1";
        };
        networking.firewall.checkReversePath = false;
        environment.systemPackages = [ pkgs.netcat ];
        networking.wg-quick.interfaces.wg0 = {
          address = [
            "10.100.1.2/32"
            "${phone6}:2/128"
          ];
          privateKey = keys.phone.private;
          peers = [
            {
              publicKey = keys.wg0.public;
              endpoint = "203.0.113.10:51821";
              allowedIPs = [
                "0.0.0.0/0"
                "::/0"
              ];
              persistentKeepalive = 25;
            }
          ];
        };
      };

    hermes = meshNode "hermes" {
      role = "laptop";
      vlans = [ 1 ];
      addresses.eth1 = [ (addr "203.0.113.30" 24) ];
      gateway = {
        address = "203.0.113.1";
        interface = "eth1";
      };
      extra = sshServer;
    };
  };

  testScript =
    { nodes, ... }:
    ''
      import json

      start_all()

      hosts = [hermes, hestia]
      for m in [internet, homerouter, olympus, phone] + hosts:
          m.wait_for_unit("multi-user.target")
      internet.wait_for_unit("nginx.service")
      internet.wait_for_unit("dnsmasq.service")

      ips4 = {"olympus": "10.100.0.1", "hestia": "10.100.0.2", "hermes": "10.100.0.3"}
      ips6 = {"olympus": "fdaa:e184:83f::1", "hestia": "fdaa:e184:83f::2", "hermes": "fdaa:e184:83f::3"}
      mesh = {"olympus": olympus, "hestia": hestia, "hermes": hermes}

      with subtest("mesh: every node reaches every other, v4 and v6"):
          for m in hosts:
              m.wait_for_unit("wireguard-olympus.service")
          for src, m in mesh.items():
              for dst in mesh:
                  if src == dst:
                      continue
                  m.wait_until_succeeds(f"ping -c1 -W2 {ips4[dst]}")
                  m.wait_until_succeeds(f"ping -6 -c1 -W2 {ips6[dst]}")

      with subtest("hermes goes out directly"):
          out = hermes.succeed("curl -s --max-time 5 http://198.51.100.1/").strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"

      with subtest("ssh config.vpn follows the mesh interface, config.local is left alone"):
          hermes.succeed("test -e /home/dk/.ssh/config.vpn")
          hermes.succeed("grep -A1 '^Host hestia' /home/dk/.ssh/config.vpn | grep 10.100.0.2")
          hermes.succeed("echo 'Host keep' > /home/dk/.ssh/config.local")
          hermes.succeed("systemctl stop wireguard-olympus.service")
          hermes.fail("ping -c1 -W1 10.100.0.1")
          hermes.fail("test -e /home/dk/.ssh/config.vpn")
          hermes.succeed("grep -x 'Host keep' /home/dk/.ssh/config.local")
          # the underlay rule belongs to vpn-underlay, not to the mesh
          hermes.succeed("ip rule show | grep 5000")
          hermes.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.1")
          hermes.succeed("test -e /home/dk/.ssh/config.vpn")
          hermes.succeed("ip rule show | grep 5000")
          hermes.wait_until_succeeds("ping -6 -c1 -W2 fdaa:e184:83f::1")

      curl = "curl -s --max-time 5 http://198.51.100.1/"
      # checks that must fail: the VM network answers in milliseconds or not at all
      curl_dead = "curl -s --max-time 2 http://198.51.100.1/"
      # one egress-watcher round: the pause, then up to two probes (-W2) 1 s apart
      watch_round = ${toString nodes.hermes.vpn.probeInterval} + 5

      with subtest("egress via olympus: hermes exits from the hub, direct clears the slot"):
          hermes.succeed("systemctl start vpn-egress-olympus.service")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          hermes.succeed("ip rule show | grep 5200")
          hermes.succeed("ip rule show | grep 5300")
          hermes.succeed("ping -c1 -W2 10.100.0.2")
          hermes.succeed("ping -6 -c1 -W2 fdaa:e184:83f::1")
          hermes.succeed("vpn egress direct")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"
          hermes.fail("ip rule show | grep -E '^(5200|5300):'")
          hermes.fail("ip -6 rule show | grep -E '^(5200|5300):'")

      with subtest("egress survives a mesh stop: traffic is dropped, then returns"):
          hermes.succeed("systemctl start vpn-egress-olympus.service")
          hermes.succeed("systemctl stop wireguard-olympus.service")
          hermes.succeed("systemctl is-active vpn-egress-olympus.service")
          out = hermes.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          hermes.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.1", timeout=60)
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"

      with subtest("watcher: a dead exit drops traffic, never falls back to direct"):
          watch = "vpn-egress-watch@vpn-egress-olympus.service"
          hermes.wait_for_unit(watch)
          olympus.succeed("iptables -I FORWARD -i olympus -j DROP")
          hermes.wait_until_succeeds(f"journalctl -u '{watch}' | grep 'traffic is dropped'", timeout=120)
          hermes.fail(curl_dead)
          olympus.succeed("iptables -D FORWARD -i olympus -j DROP")
          hermes.wait_until_succeeds(f"journalctl -u '{watch}' | grep 'reachable again'", timeout=120)
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          hermes.succeed("vpn egress direct")

      with subtest("egress via hestia: exits from hestia's home NAT, refuses its LAN"):
          hermes.succeed("systemctl start vpn-egress-hestia.service")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.20", f"expected egress via hestia, got {out!r}"
          hermes.fail("ping -c1 -W1 192.168.178.2")
          hermes.succeed("systemctl start vpn-egress-olympus.service")
          hermes.fail("systemctl is-active vpn-egress-hestia.service")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          hermes.succeed("vpn egress direct")
          hermes.fail("ip addr show dev olympus | grep 10.100.12.3")

      with subtest("egress via hermes: hestia exits from hermes"):
          hestia.succeed("systemctl start vpn-egress-hermes.service")
          out = hestia.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected egress via hermes, got {out!r}"
          hestia.succeed("vpn egress direct")

      with subtest("exit offline: traffic is dropped, never sent from another exit"):
          watch = "vpn-egress-watch@vpn-egress-hestia.service"
          hermes.succeed("systemctl start vpn-egress-hestia.service")
          hermes.succeed(curl)
          hestia.succeed("systemctl stop wireguard-olympus.service")
          out = hermes.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          hermes.wait_until_succeeds(f"journalctl -u '{watch}' | grep 'traffic is dropped'", timeout=120)
          hestia.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds(f"{curl} | grep -x 203.0.113.20", timeout=120)
          hermes.succeed("vpn egress direct")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"

      # Run as root: the polkit rule that lets dk flip these units is not imported here.
      # Read-only `vpn status` is also checked as dk.
      with subtest("vpn wrapper: switching, status, exclusivity"):
          egress_units = ["olympus", "hestia"]

          def check_exclusive(m, expect):
              active = [
                  u for u in egress_units
                  if m.execute(f"systemctl is-active --quiet vpn-egress-{u}.service")[0] == 0
              ]
              assert active == expect, f"active egress units {active}, expected {expect}"
              for fam in ["-4", "-6"]:
                  n = int(m.succeed(f"ip {fam} rule show pref 5300 | wc -l").strip())
                  assert n == len(expect), f"{n} pref-5300 rules in {fam}, expected {len(expect)}"

          def short(m):
              return m.succeed("vpn status --short").strip()

          hermes.succeed("vpn egress hestia")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.20", f"expected egress via hestia, got {out!r}"
          assert short(hermes) == "hestia", short(hermes)
          assert hermes.succeed("su - dk -c 'vpn status --short'").strip() == "hestia"
          status = json.loads(hermes.succeed("vpn status --json"))
          assert status == {"text": "hestia", "state": "Info"}, status
          assert "exit: hestia" in hermes.succeed("vpn status")
          check_exclusive(hermes, ["hestia"])

          hermes.succeed("vpn egress olympus")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          assert short(hermes) == "olympus", short(hermes)
          check_exclusive(hermes, ["olympus"])

          hermes.succeed("vpn egress direct")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"
          assert short(hermes) == "direct", short(hermes)
          status = json.loads(hermes.succeed("vpn status --json"))
          assert status == {"text": "direct", "state": "Idle"}, status
          check_exclusive(hermes, [])

          hermes.fail("vpn egress nowhere")
          hermes.succeed("vpn home on")
          assert short(hermes) == "direct +home", short(hermes)
          hermes.succeed("vpn home off")
          assert short(hermes) == "direct", short(hermes)
          hermes.succeed("vpn mesh off")
          hermes.fail("ping -c1 -W1 10.100.0.1")
          assert "mesh: down" in hermes.succeed("vpn status")
          hermes.succeed("vpn mesh on")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.1")
          assert "mesh: up" in hermes.succeed("vpn status")

      with subtest("vpn wrapper: kernel state without a unit is inconsistent"):
          # a slot nobody holds blocks (traffic is dropped); it is not a contradiction
          hermes.succeed("ip rule add pref 5300 lookup 2100")
          rc, out = hermes.execute("vpn status --short")
          assert rc == 1 and out.strip() == "blocked", (rc, out)
          assert json.loads(hermes.succeed("vpn status --json")) == {"text": "blocked", "state": "Critical"}
          hermes.succeed("ip rule del pref 5300")
          # an owner marker without a unit holding it is a contradiction
          hermes.succeed("echo vpn-egress-olympus > /run/vpn-egress")
          rc, out = hermes.execute("vpn status --short")
          assert rc == 1 and out.strip() == "inconsistent", (rc, out)
          assert json.loads(hermes.succeed("vpn status --json")) == {"text": "inconsistent", "state": "Critical"}
          hermes.succeed("rm /run/vpn-egress")
          assert short(hermes) == "direct", short(hermes)

          # a tukl link outside wg-quick-tukl: flagged, and the egress units refuse to start
          hermes.succeed("ip link add tukl type dummy")
          rc, out = hermes.execute("vpn status --short")
          assert rc == 1 and out.strip() == "inconsistent", (rc, out)
          hermes.fail("vpn egress olympus")
          hermes.fail("ip rule show pref 5300 | grep .")
          hermes.succeed("ip link del tukl")
          hermes.succeed("systemctl reset-failed vpn-egress-olympus.service")
          assert short(hermes) == "direct", short(hermes)

      with subtest("vpn wrapper: a dead exit shows as !down"):
          hermes.succeed("vpn egress hestia")
          hestia.succeed("systemctl stop wireguard-olympus.service")
          hermes.wait_until_succeeds('test "$(vpn status --short)" = "hestia !down"', timeout=120)
          status = json.loads(hermes.succeed("vpn status --json"))
          assert status == {"text": "hestia !down", "state": "Critical"}, status
          hestia.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds('test "$(vpn status --short)" = hestia', timeout=120)
          hermes.succeed("vpn egress direct")
          hermes.fail("ls /run/vpn-egress-watch/*.down")
          check_exclusive(hermes, [])
      home = "192.168.178.2"

      with subtest("home switch: hermes reaches the LAN only while vpn-home is on"):
          hermes.fail(f"ping -c1 -W1 {home}")
          hermes.succeed("systemctl start vpn-home.service")
          hermes.wait_until_succeeds(f"ping -c1 -W2 {home}")
          hermes.succeed("systemctl start vpn-egress-olympus.service")
          hermes.succeed(f"ping -c1 -W2 {home}")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          hermes.succeed("vpn egress direct")
          hermes.succeed("systemctl stop vpn-home.service")
          hermes.fail(f"ping -c1 -W1 {home}")
          hermes.fail("ip rule show | grep 5100")

      with subtest("home switch: stopping the mesh stops vpn-home"):
          hermes.succeed("systemctl start vpn-home.service")
          hermes.succeed("systemctl stop wireguard-olympus.service")
          hermes.fail("systemctl is-active vpn-home.service")
          hermes.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.1")
          hermes.fail(f"ping -c1 -W1 {home}")

      with subtest("home switch: an exit's traffic never reaches the LAN"):
          hermes.succeed("systemctl start vpn-egress-hestia.service")
          hermes.fail(f"ping -c1 -W1 {home}")
          hermes.succeed("vpn egress direct")

      with subtest("home switch: olympus reaches the LAN only while vpn-home is on"):
          olympus.fail(f"ping -c1 -W1 {home}")
          olympus.succeed("systemctl start vpn-home.service")
          olympus.wait_until_succeeds(f"ping -c1 -W2 {home}")
          olympus.succeed("systemctl stop vpn-home.service")
          olympus.fail(f"ping -c1 -W1 {home}")

      with subtest("phone: exits via olympus by default, sees no mesh host"):
          olympus.wait_for_unit("vpn-hub-nft.service")
          phone.wait_for_unit("wg-quick-wg0.service")
          phone.wait_until_succeeds("ping -c1 -W2 10.100.1.1")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected phone egress via olympus, got {out!r}"
          phone.fail("ping -c1 -W1 10.100.0.2")

      with subtest("phone: hosts on/off gates the mesh hosts"):
          olympus.succeed("vpn-phone phone1 hosts on")
          phone.wait_until_succeeds("ping -c1 -W2 10.100.0.2")
          olympus.succeed("vpn-phone phone1 hosts off")
          phone.wait_until_fails("ping -c1 -W1 10.100.0.2")
          phone.fail("ping -c1 -W1 192.168.178.2")

      with subtest("phone: home on/off gates the home LAN"):
          phone.fail(f"ping -c1 -W1 {home}")
          olympus.succeed("vpn-phone phone1 home on")
          phone.wait_until_succeeds(f"ping -c1 -W2 {home}")
          olympus.succeed("vpn-phone phone1 home off")
          phone.wait_until_fails(f"ping -c1 -W1 {home}")

      with subtest("phone: egress via hestia and hermes"):
          olympus.succeed("vpn-phone phone1 egress hestia")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.20", f"expected phone egress via hestia, got {out!r}"
          olympus.succeed("vpn-phone phone1 egress hermes")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected phone egress via hermes, got {out!r}"

      with subtest("phone: a dead exit drops the traffic, never falls back to olympus"):
          hermes.succeed("systemctl stop wireguard-olympus.service")
          out = phone.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          hermes.succeed("systemctl start wireguard-olympus.service")
          phone.wait_until_succeeds(f"{curl} | grep -x 203.0.113.30", timeout=60)

      with subtest("phone: reloading the hub keeps the phone rules"):
          olympus.succeed("systemctl reload vpn-hub-nft.service")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected phone egress via hermes, got {out!r}"

      with subtest("phone: list, then back to olympus"):
          listing = olympus.succeed("vpn-phone list")
          assert "phone1" in listing and "hermes" in listing, listing
          olympus.succeed("vpn-phone phone1 egress olympus")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected phone egress via olympus, got {out!r}"
          olympus.fail("ip rule show | grep 3500")

      with subtest("phone: db changes re-apply, reading the db does not retrigger"):
          olympus.succeed("vpn-phone phone1 egress hestia")
          olympus.succeed("ip rule show | grep 3500")
          olympus.succeed("sqlite3 /var/lib/wg-easy/wg-easy.db \"UPDATE clients_table SET enabled = 0\"")
          olympus.wait_until_fails("ip rule show | grep 3500")
          olympus.succeed("sqlite3 /var/lib/wg-easy/wg-easy.db \"UPDATE clients_table SET enabled = 1\"")
          olympus.wait_until_succeeds("ip rule show | grep 3500")
          olympus.succeed("vpn-phone phone1 egress olympus")
          olympus.sleep(3)
          n = olympus.succeed("journalctl -u vpn-phones.service -o cat | grep -c 'db changed'").strip()
          for _ in range(3):
              olympus.succeed("vpn-phone list")
          olympus.sleep(3)
          m = olympus.succeed("journalctl -u vpn-phones.service -o cat | grep -c 'db changed'").strip()
          assert n == m, f"vpn-phones keeps re-running: {n} -> {m}"
          olympus.succeed("systemctl is-active vpn-phones.service")

      with subtest("phone: an unreadable db keeps the rules, and apply is retried"):
          db = "/var/lib/wg-easy/wg-easy.db"
          olympus.succeed("vpn-phone phone1 egress hestia")
          olympus.succeed(f"sqlite3 {db} 'ALTER TABLE clients_table RENAME TO clients_gone'")
          olympus.wait_until_succeeds("journalctl -u vpn-phones.service -o cat | grep -q 'nothing changed'", timeout=60)
          olympus.fail("vpn-phone apply")
          olympus.succeed("ip rule show | grep 3500")
          # the gate and the mesh do not fall with it
          olympus.succeed("systemctl reload vpn-hub-nft.service")
          olympus.succeed("systemctl is-active vpn-hub-nft.service wireguard-olympus.service")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.20", f"expected phone egress via hestia, got {out!r}"
          olympus.succeed(f"sqlite3 {db} 'ALTER TABLE clients_gone RENAME TO clients_table'")
          olympus.wait_until_succeeds("systemctl is-active vpn-phones.service", timeout=60)
          olympus.succeed("vpn-phone phone1 egress olympus")

      # What hestia sends out of eth1 (-Q out) while homerouter probes it, with
      # the arrival at hestia (-Q in) as the control that the probe got there.
      def probe_router(src_ip):
          hestia.succeed("rm -f /tmp/in.cap /tmp/out.cap")
          for d in ["in", "out"]:
              hestia.execute(f"nohup timeout 12 tcpdump -nl -i eth1 -Q {d} -c1 'icmp and dst 198.51.100.1' >/tmp/{d}.cap 2>&1 &")
          for d in ["in", "out"]:
              hestia.wait_until_succeeds(f"grep -q 'listening on' /tmp/{d}.cap")
          homerouter.execute(f"ping -c3 -W1 -I {src_ip} 198.51.100.1")
          hestia.sleep(1)
          arrived = hestia.execute("grep -q 'ICMP echo request' /tmp/in.cap")[0] == 0
          forwarded = hestia.execute("grep -q 'ICMP echo request' /tmp/out.cap")[0] == 0
          return arrived, forwarded

      with subtest("exit gate: a LAN neighbour cannot use hestia as a router"):
          hestia.succeed("test $(sysctl -n net.ipv4.conf.all.forwarding) = 1")
          homerouter.succeed("ip route replace 198.51.100.1/32 via 192.168.178.32")
          arrived, forwarded = probe_router("192.168.178.2")
          assert arrived and not forwarded, (arrived, forwarded)

      with subtest("exit gate: a spoofed mesh source is neither forwarded nor masqueraded"):
          homerouter.succeed("ip addr add 10.100.0.9/32 dev lo")
          homerouter.succeed("ip route replace 198.51.100.1/32 via 192.168.178.32 src 10.100.0.9")
          arrived, forwarded = probe_router("10.100.0.9")
          assert arrived and not forwarded, (arrived, forwarded)
          homerouter.succeed("ip route del 198.51.100.1/32; ip addr del 10.100.0.9/32 dev lo")

      with subtest("exit gate: relayed traffic still works and may not leave via tukl"):
          hermes.succeed("vpn egress hestia")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.20", f"expected egress via hestia, got {out!r}"
          hestia.succeed("ip link add tukl type dummy; ip link set tukl up; ip addr add 192.0.2.1/24 dev tukl")
          hestia.succeed("ip route replace 198.51.100.1/32 dev tukl")
          hermes.fail(curl_dead)
          hestia.succeed("nft list chain inet vpn-exit forward | grep 'oifname \"tukl\"' | grep -v 'packets 0 '")
          hestia.succeed("ip link del tukl")
          hermes.succeed("vpn egress direct")

      with subtest("exit gate: languard follows the networks the exit joins and leaves"):
          hestia.wait_for_unit("vpn-languard-watch.service")
          hestia.succeed("ip link add dum0 type dummy; ip link set dum0 up")
          hestia.succeed("ip addr add 10.77.0.1/24 dev dum0")
          hestia.succeed("ip -6 addr add 2001:db8:1:2::1/64 dev dum0 nodad")
          hestia.wait_until_succeeds("nft list set inet vpn-exit lan4 | grep 10.77.0.0/24")
          # a global /64 is widened to the /56 around it
          hestia.wait_until_succeeds("nft list set inet vpn-exit lan6 | grep -F 2001:db8:1::/56")
          hestia.fail("nft list set inet vpn-exit lan6 | grep -F 2001:db8:1:2::/64")
          hestia.succeed("ip link del dum0")
          hestia.wait_until_fails("nft list set inet vpn-exit lan4 | grep 10.77.0.0/24")
          hestia.wait_until_fails("nft list set inet vpn-exit lan6 | grep -F 2001:db8:1::/56")

      with subtest("gates: loaded before the network, required by the mesh, reloaded without a bounce"):
          for m, gate in [(olympus, "vpn-hub-nft"), (hestia, "vpn-exit-nft")]:
              assert "network-pre.target" in m.succeed(f"systemctl show -p Before --value {gate}.service")
              props = m.succeed("systemctl show -p Requires -p After wireguard-olympus.service")
              assert props.count(f"{gate}.service") == 2, props
              before = m.succeed("systemctl show -p InvocationID --value wireguard-olympus.service")
              m.succeed(f"systemctl reload {gate}.service")
              assert before == m.succeed("systemctl show -p InvocationID --value wireguard-olympus.service")
          # the mesh cannot stay up (or start) without its gate
          hestia.succeed("systemctl stop vpn-exit-nft.service")
          hestia.fail("systemctl is-active wireguard-olympus.service")
          hestia.succeed("systemctl start wireguard-olympus.service")
          hestia.succeed("systemctl is-active vpn-exit-nft.service")
          hestia.wait_until_succeeds("ping -c1 -W2 10.100.0.1")
          hestia.wait_until_succeeds("nft list set inet vpn-exit lan4 | grep 192.168.178.0/24")

      with subtest("hub: a missing exit link drops the phone's traffic, never sends it out of olympus"):
          hestia.succeed("systemctl start vpn-languard-watch.service")
          olympus.succeed("vpn-phone phone1 egress hermes")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected phone egress via hermes, got {out!r}"
          for f in ["-4", "-6"]:
              olympus.succeed(f"ip {f} route show table 2003 | grep blackhole")
          olympus.succeed("ip link del vpn-hermes")
          out = phone.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          # the fallback also holds while the whole mesh unit is down
          olympus.succeed("systemctl stop wireguard-olympus.service")
          olympus.succeed("ip route show table 2003 | grep blackhole")
          out = phone.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          # the hub re-handshakes with the spokes itself (vpn-hub-endpoints)
          olympus.succeed("systemctl start wireguard-olympus.service")
          phone.wait_until_succeeds(f"{curl} | grep -x 203.0.113.30", timeout=20)
          hestia.wait_until_succeeds("ping -c1 -W2 10.100.0.1", timeout=20)
          olympus.succeed("vpn-phone phone1 egress olympus")

      with subtest("hub: phones reach the internet, not private or metadata ranges behind the uplink"):
          internet.succeed("ip addr add 169.254.169.254/32 dev lo; ip addr add 10.55.0.1/32 dev lo")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected phone egress via olympus, got {out!r}"
          phone.fail("curl -s --max-time 2 http://169.254.169.254/")
          phone.fail("curl -s --max-time 2 http://10.55.0.1/")
          olympus.succeed("nft list chain inet vpn-hub forward | grep 169.254.0.0/16 | grep -v 'packets 0 '")
          # olympus itself is not subject to the phone gate
          olympus.succeed("curl -s --max-time 5 http://10.55.0.1/")

      with subtest("hub: the internet cannot open connections into the mesh"):
          internet.succeed("ip route add 10.100.0.2/32 via 203.0.113.10")
          hestia.succeed("rm -f /tmp/hub.cap")
          hestia.execute("nohup timeout 12 tcpdump -nl -i olympus -c1 'icmp and src 203.0.113.1' >/tmp/hub.cap 2>&1 &")
          hestia.wait_until_succeeds("grep -q 'listening on' /tmp/hub.cap")
          internet.execute("ping -c3 -W1 10.100.0.2")
          hestia.sleep(1)
          hestia.fail("grep -q 'ICMP echo request' /tmp/hub.cap")
          olympus.succeed("nft list chain inet vpn-hub forward | grep '\"eth1\".*\"olympus\".*drop' | grep -v 'packets 0 '")
          internet.succeed("ip route del 10.100.0.2/32")

      with subtest("sshd: reachable over the mesh and from the home LAN, closed to the internet"):
          for m in hosts:
              m.wait_for_unit("sshd.service")
          hermes.succeed("nc -z -w2 10.100.0.2 22")
          homerouter.succeed("nc -z -w2 192.168.178.32 22")
          internet.fail("nc -z -w1 203.0.113.30 22")
      with subtest("phone: malformed db rows are skipped, never reach nft or ip"):
          olympus.succeed("vpn-phone phone1 egress hestia")
          olympus.succeed(
              "sqlite3 /var/lib/wg-easy/wg-easy.db \""
              "INSERT INTO clients_table VALUES "
              "('${keys.hermes.public}', '10.100.1.5 }; delete table inet vpn-hub', '${phone6}:5', 'evil' || char(10) || 'x' || char(9) || 'y', 1, 'wg0'), "
              "('${keys.hermes.public}', '10.100.2.7', '${phone6}:6', 'outside', 1, 'wg0'), "
              "('${keys.hermes.public}', '10.100.1.8', 'fdcc:ad94:bacf:61a5::cafe:8', 'outside6', 1, 'wg0'), "
              "('not-a-key', '10.100.1.9', '${phone6}:9', 'badkey', 1, 'wg0'), "
              "('${keys.hermes.public}', '10.100.1.10', '${phone6}:a', 'enabled-true', 'true', 'wg0');\""
          )
          err = olympus.succeed("vpn-phone apply 2>&1 >/dev/null")
          assert err.count("skipping malformed") >= 4, err
          olympus.succeed("nft list table inet vpn-hub")
          olympus.succeed("ip rule show | grep 3500 | grep -c 10.100.1.2")
          olympus.fail("ip rule show | grep -E '10.100.(1.(5|8|9|10)|2.7)'")
          listing = olympus.succeed("vpn-phone list 2>/dev/null")
          assert "phone1" in listing and "evil" not in listing, listing
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.20", f"expected phone egress via hestia, got {out!r}"
          olympus.succeed("sqlite3 /var/lib/wg-easy/wg-easy.db \"DELETE FROM clients_table WHERE name <> 'phone1'\"")
          olympus.succeed("vpn-phone phone1 egress olympus")

      with subtest("phone: revoking hosts or changing egress ends established flows"):
          olympus.succeed("vpn-phone phone1 hosts on")
          phone.succeed("(ping -i 0.2 10.100.0.2 > /tmp/ping.log 2>&1 &)")
          olympus.wait_until_succeeds("conntrack -L -s 10.100.1.2 -d 10.100.0.2 2>&1 | grep -q icmp")
          olympus.succeed("vpn-phone phone1 hosts off")
          olympus.succeed("test -z \"$(conntrack -L -s 10.100.1.2 2>/dev/null)\"")
          phone.succeed("pkill ping")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected phone egress via olympus, got {out!r}"
          olympus.succeed("conntrack -L -s 10.100.1.2 2>/dev/null | grep -q 198.51.100.1")
          olympus.succeed("vpn-phone phone1 egress hestia")
          olympus.succeed("test -z \"$(conntrack -L -s 10.100.1.2 2>/dev/null)\"")
          olympus.succeed("vpn-phone phone1 egress olympus")
          olympus.succeed("systemctl show -p RestartUSec -p StartLimitIntervalUSec vpn-phones.service | grep -x -e RestartUSec=5s -e StartLimitIntervalUSec=0")

      with subtest("phone: wg-easy interface hooks are cleared and wg-easy restarted"):
          db = "/var/lib/wg-easy/wg-easy.db"
          before = olympus.succeed("systemctl show -p InvocationID --value podman-wg-easy.service").strip()
          olympus.succeed(f"sqlite3 {db} \"UPDATE hooks_table SET post_up = 'touch /tmp/hook-ran'\"")
          olympus.wait_until_succeeds(f"test \"$(sqlite3 {db} 'SELECT count(*) FROM hooks_table WHERE length(post_up) > 0')\" = 0")
          olympus.wait_until_succeeds("journalctl -u vpn-phones.service -p err -o cat | grep -q 'interface hooks are set'")
          olympus.wait_until_succeeds(f"test \"$(systemctl show -p InvocationID --value podman-wg-easy.service)\" != {before}")
          olympus.succeed("systemctl is-active vpn-phones.service")
      with subtest("A1: a full tunnel never carries the home lan"):
          hermes.succeed("vpn egress olympus")
          hermes.fail(f"ping -c1 -W1 {home}")
          hermes.succeed("systemctl start vpn-home.service")
          hermes.wait_until_succeeds(f"ping -c1 -W2 {home}")
          hermes.succeed("systemctl stop vpn-home.service")
          hermes.fail(f"ping -c1 -W1 {home}")
          hermes.succeed("vpn egress direct")

      with subtest("A2: a vanished tunnel route drops, never falls through to direct"):
          hermes.succeed("vpn egress olympus")
          hermes.succeed("ip route del default dev olympus table 2100")
          hermes.succeed("ip -6 route del default dev olympus table 2100")
          out = hermes.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          hermes.succeed("vpn egress direct")

      with subtest("A6: gatewayed routes pushed into main cannot pull traffic around the tunnel"):
          watch = "vpn-egress-watch@vpn-egress-olympus.service"
          hermes.succeed("vpn egress olympus")
          hermes.succeed("ip route show table 2150 | grep -F 10.100.0.0/24")
          hermes.succeed("ip route show table 2150 | grep -F 203.0.113.0/24")
          hermes.fail("ip route show table 2150 | grep default")
          hermes.succeed("ip route add 0.0.0.0/1 via 203.0.113.1 dev eth1")
          hermes.succeed("ip route add 128.0.0.0/1 via 203.0.113.1 dev eth1")
          hermes.sleep(3)
          hermes.fail("ip route show table 2150 | grep -E '^(0.0.0.0|128.0.0.0)/1 '")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          hermes.sleep(watch_round)
          hermes.fail(f"journalctl -u '{watch}' | grep 'path left'")
          # a network address appearing later is picked up by the follower
          hermes.succeed("ip addr add 198.18.0.1/24 dev eth1")
          hermes.wait_until_succeeds("ip route show table 2150 | grep -F 198.18.0.0/24")
          hermes.succeed("ip addr del 198.18.0.1/24 dev eth1")
          hermes.wait_until_fails("ip route show table 2150 | grep -F 198.18.0.0/24")
          hermes.succeed("ip route del 0.0.0.0/1 via 203.0.113.1 dev eth1")
          hermes.succeed("ip route del 128.0.0.0/1 via 203.0.113.1 dev eth1")
          hermes.succeed("vpn egress direct")
          hermes.fail("systemctl is-active vpn-onlink.service")
          hermes.fail("ip route show table 2150 | grep .")

      def poll_start():
          hermes.succeed("rm -f /tmp/poll.log")
          hermes.succeed(
              "systemd-run --unit=poll -p StandardOutput=file:/tmp/poll.log -E PATH=$PATH "
              "sh -c 'while true; do curl -s --max-time 2 http://198.51.100.1/ || echo fail; sleep 0.1; done'"
          )

      def poll_stop():
          hermes.succeed("systemctl stop poll.service")
          return hermes.succeed("cat /tmp/poll.log").split()

      with subtest("A3: switching exits never shows the direct address"):
          hermes.succeed("vpn egress hestia")
          poll_start()
          for target in ["olympus", "hestia", "olympus", "hestia"]:
              hermes.succeed(f"vpn egress {target}")
              hermes.sleep(1)
          seen = poll_stop()
          assert "203.0.113.30" not in seen, f"direct address leaked during a switch: {seen}"
          assert {"203.0.113.10", "203.0.113.20"} <= set(seen), seen

      with subtest("A3: a failed switch stays dropped and reports inconsistent, direct recovers"):
          hermes.succeed("ip link add tukl type dummy")
          err = hermes.fail("vpn egress olympus 2>&1")
          assert "stays dropped" in err, err
          out = hermes.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          rc, out = hermes.execute("vpn status --short")
          assert rc == 1 and out.strip() == "inconsistent", (rc, out)
          hermes.succeed("ip link del tukl")
          rc, out = hermes.execute("vpn status --short")
          assert rc == 1 and out.strip() == "blocked", (rc, out)
          hermes.succeed("vpn egress direct")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"
          assert short(hermes) == "direct", short(hermes)
          check_exclusive(hermes, [])
          hermes.succeed("systemctl reset-failed vpn-egress-olympus.service")

      with subtest("A3: a failed switch from direct says that traffic is still direct"):
          hermes.succeed("ip link add tukl type dummy")
          err = hermes.fail("vpn egress olympus 2>&1")
          assert "still goes out directly" in err, err
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"
          hermes.succeed("ip link del tukl")
          hermes.succeed("systemctl reset-failed vpn-egress-olympus.service")

      with subtest("A4: a mesh restart drops, never leaks, and the egress comes back by itself"):
          for target, address in [("olympus", "203.0.113.10"), ("hestia", "203.0.113.20")]:
              hermes.succeed(f"vpn egress {target}")
              poll_start()
              hermes.succeed("systemctl restart wireguard-olympus.service")
              hermes.wait_until_succeeds(f"{curl} | grep -x {address}", timeout=60)
              hermes.sleep(1)
              seen = poll_stop()
              assert "203.0.113.30" not in seen, f"direct address leaked during a mesh restart: {seen}"
              assert address in seen, seen
              hermes.succeed(f"systemctl is-active vpn-egress-{target}.service")
          # the peer unit alone, as its Restart= does after a hard DNS error
          hermes.succeed("systemctl restart --no-block wireguard-olympus-peer-olympus-refresh.service")
          hermes.wait_until_succeeds("systemctl is-active wireguard-olympus-peer-olympus-refresh.service", timeout=60)
          hermes.wait_until_succeeds(f"{curl} | grep -x 203.0.113.20", timeout=60)
          assert hermes.succeed("cat /var/lib/vpn-endpoint/olympus").strip() == "203.0.113.10:51820"
          hermes.succeed("vpn egress direct")

      with subtest("A4: mesh off means direct"):
          hermes.succeed("vpn egress olympus")
          hermes.succeed("vpn mesh off")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"
          hermes.fail("ip rule show | grep -E '^(5200|5300):'")
          check_exclusive(hermes, [])
          hermes.succeed("vpn mesh on")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.1")
          assert short(hermes) == "direct", short(hermes)

      with subtest("C2: odd spellings and duplicate addresses neither break apply nor leave stale set entries"):
          db = "/var/lib/wg-easy/wg-easy.db"
          ka, kb, kc = "A" * 43 + "=", "B" * 43 + "=", "C" * 43 + "="
          olympus.succeed(
              f"sqlite3 {db} \""
              f"INSERT INTO clients_table VALUES "
              f"('{ka}', '10.100.1.20', 'FDCC:AD94:BACF:61A4:0000:0000:CAFE:0014', 'upper', 1, 'wg0'), "
              f"('{kb}', '10.100.1.30', '${phone6}:1e', 'dup1', 1, 'wg0'), "
              f"('{kc}', '10.100.1.30', '${phone6}:1f', 'dup2', 1, 'wg0');\""
          )
          err = olympus.succeed("vpn-phone apply 2>&1 >/dev/null")
          assert err.count("used by another row") == 2, err
          olympus.succeed("vpn-phone upper hosts on")
          olympus.succeed("vpn-phone upper hosts on")
          olympus.succeed("nft list set inet vpn-hub phone_hosts6 | grep -q 'fdcc:ad94:bacf:61a4::cafe:14'")
          olympus.succeed("nft list set inet vpn-hub phone_hosts | grep -q 10.100.1.20")
          olympus.succeed("vpn-phone upper egress hestia")
          olympus.succeed("vpn-phone upper egress hestia")
          olympus.succeed("ip -6 rule show pref 3500 | grep -c 'fdcc:ad94:bacf:61a4::cafe:14' | grep -x 1")
          olympus.succeed("ip rule show pref 3500 | grep -c 10.100.1.20 | grep -x 1")
          olympus.fail("ip rule show pref 3500 | grep -e 10.100.1.30")
          # a rule that already exists, or one that vanished behind its back
          olympus.succeed("ip -6 rule del from fdcc:ad94:bacf:61a4::cafe:14/128 pref 3500")
          olympus.succeed("ip rule add from 10.100.1.20/32 lookup 2012 pref 3500 || true")
          olympus.succeed("vpn-phone upper egress hestia")
          olympus.succeed("ip -6 rule show pref 3500 | grep -c 'fdcc:ad94:bacf:61a4::cafe:14' | grep -x 1")
          olympus.succeed("vpn-phone upper hosts off")
          olympus.fail("nft list set inet vpn-hub phone_hosts6 | grep -q cafe:14")
          olympus.fail("nft list set inet vpn-hub phone_hosts | grep -q 10.100.1.20")
          olympus.succeed("vpn-phone upper egress olympus")
          olympus.fail("ip rule show pref 3500 | grep -e 10.100.1.20 -e 10.100.1.30")
          olympus.fail("ip -6 rule show pref 3500 | grep -e cafe:14")
          olympus.succeed("ip rule show pref 3500 | grep -c 10.100.1.2 || true")
          olympus.succeed(f"sqlite3 {db} \"DELETE FROM clients_table WHERE name <> 'phone1'\"")
          olympus.succeed("vpn-phone apply")
          out = phone.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected phone egress via olympus, got {out!r}"
      with subtest("B2/M4: a host that owns no lan is mesh-only; a claimed home prefix opens nothing"):
          internet.succeed("ip addr add 192.168.178.99/32 dev lo")
          hermes.succeed("ip route add 192.168.178.99/32 via 203.0.113.1")
          hestia.succeed("ip route add 192.168.178.99/32 via 192.168.178.2")
          internet.fail("nc -z -w1 -s 192.168.178.99 203.0.113.30 22")
          # the owner still takes the real lan
          homerouter.succeed("nc -z -w2 192.168.178.32 22")
          hermes.fail("iptables -S nixos-fw | grep -F 192.168.178")
          hestia.succeed("iptables -S nixos-fw | grep -F 192.168.178.0/24")
          hermes.succeed("ip route del 192.168.178.99/32")
          hestia.succeed("ip route del 192.168.178.99/32")
          internet.succeed("ip addr del 192.168.178.99/32 dev lo")

      with subtest("B2/M5: a phone with home on reaches the lan, not the exit host's own services"):
          olympus.succeed("vpn-phone phone1 hosts off")
          olympus.succeed("vpn-phone phone1 home on")
          phone.wait_until_succeeds("ping -c1 -W2 192.168.178.2")
          phone.fail("nc -z -w1 192.168.178.32 22")
          phone.fail("ping -c1 -W1 192.168.178.32")
          # hosts on: the mesh address is the way to the host itself
          olympus.succeed("vpn-phone phone1 hosts on")
          phone.wait_until_succeeds("nc -z -w2 10.100.0.2 22")
          olympus.succeed("vpn-phone phone1 hosts off")
          olympus.succeed("vpn-phone phone1 home off")
          # a mesh host still reaches hestia's lan address
          hermes.succeed("nc -z -w2 10.100.0.2 22")

      with subtest("B2/L1: invalid packets from the uplink never enter the mesh"):
          internet.succeed("ip route add 10.100.0.2/32 via 203.0.113.10")
          hestia.succeed("rm -f /tmp/inv.cap")
          hestia.execute("nohup timeout 15 tcpdump -nl -i olympus 'tcp and dst port 22 and src 203.0.113.1' >/tmp/inv.cap 2>&1 &")
          hestia.wait_until_succeeds("grep -q 'listening on' /tmp/inv.cap")
          internet.succeed("python3 ${rawRst} 203.0.113.1 10.100.0.2")
          internet.succeed("python3 ${rawRst} 203.0.113.1 10.100.0.2")
          hestia.sleep(1)
          hestia.fail("grep -q 'Flags \\[R\\]' /tmp/inv.cap")
          # the same packet towards the hub itself shows the sender works
          olympus.succeed("rm -f /tmp/inv.cap")
          olympus.execute("nohup timeout 10 tcpdump -nl -i eth1 'tcp and dst port 22 and src 203.0.113.1' >/tmp/inv.cap 2>&1 &")
          olympus.wait_until_succeeds("grep -q 'listening on' /tmp/inv.cap")
          internet.succeed("python3 ${rawRst} 203.0.113.1 203.0.113.10")
          olympus.wait_until_succeeds("grep -q 'Flags \\[R\\]' /tmp/inv.cap", timeout=10)
          internet.succeed("ip route del 10.100.0.2/32")

      with subtest("B2/L2: reloading the exit gate never leaves lan4 empty"):
          hestia.succeed("""
            ( for i in $(seq 400); do
                nft list set inet vpn-exit lan4 | grep -q 192.168.178.0/24 || echo EMPTY
              done ) >/tmp/lan4.log 2>&1 &
            echo $! >/tmp/lan4.pid
          """)
          for _ in range(5):
              hestia.succeed("systemctl reload vpn-exit-nft.service")
          hestia.succeed("while kill -0 $(cat /tmp/lan4.pid) 2>/dev/null; do sleep 0.2; done")
          hestia.succeed("test ! -s /tmp/lan4.log")

      with subtest("B2/L5: an on-link prefix at the hub does not capture an exit's traffic"):
          olympus.succeed("ip link add dum0 type dummy; ip link set dum0 up; ip addr add 192.0.2.10/24 dev dum0")
          internet.succeed("ip addr add 192.0.2.1/32 dev lo")
          for f, n in [("-4", 3), ("-6", 2)]:
              olympus.succeed(f"ip {f} rule show | grep -c '^2000:.*to .*suppress_prefixlength 0' | grep -qx {n}")
          olympus.succeed("vpn-phone phone1 egress hestia")
          out = phone.succeed("curl -s --max-time 5 http://192.0.2.1/").strip()
          assert out == "203.0.113.20", f"expected 192.0.2.1 via hestia, got {out!r}"
          # the hub's own traffic keeps using the on-link route
          olympus.succeed("ip route get 192.0.2.1 | grep -w dum0")
          olympus.succeed("vpn-phone phone1 egress olympus")
          olympus.succeed("ip link del dum0")
          internet.succeed("ip addr del 192.0.2.1/32 dev lo")

      with subtest("B2/L6: the languard watcher misses nothing around its start"):
          hestia.succeed("systemctl restart vpn-languard-watch.service")
          hestia.succeed("ip link add dum1 type dummy; ip link set dum1 up; ip addr add 10.78.0.1/24 dev dum1")
          hestia.wait_until_succeeds("nft list set inet vpn-exit lan4 | grep 10.78.0.0/24")
          hestia.succeed("ip link del dum1")
          hestia.wait_until_fails("nft list set inet vpn-exit lan4 | grep 10.78.0.0/24")
      # Any packet leaving eth1 for `dst` while a tunnel is selected is a leak: the
      # tunnel's own traffic goes to the hub, never to the destination.
      def leak_start(tag, dst="198.51.100.1"):
          hermes.succeed(f"rm -f /tmp/leak-{tag}.txt")
          hermes.succeed(f"systemd-run --unit=leak-{tag} -p StandardOutput=file:/tmp/leak-{tag}.txt tcpdump -nl -i eth1 -Q out 'dst host {dst}'")
          hermes.succeed(f"systemd-run --unit=gen-{tag} ping -i 0.01 {dst}")
          hermes.succeed(
              f"systemd-run --unit=gen2-{tag} -E PATH=$PATH sh -c "
              f"'while true; do curl -s --max-time 1 http://{dst}/ >/dev/null; sleep 0.05; done'"
          )
          hermes.wait_until_succeeds(f"grep -q 'listening on' /tmp/leak-{tag}.txt")

      def leak_stop(tag):
          hermes.sleep(2)
          hermes.execute(f"systemctl stop gen-{tag} gen2-{tag}")
          hermes.sleep(1)
          hermes.execute(f"systemctl stop leak-{tag}")
          out = hermes.succeed(f"cat /tmp/leak-{tag}.txt")
          # packet lines only (tcpdump's banner and summary share the file)
          return [l for l in out.splitlines() if " > " in l]

      with subtest("H1: stop and restart of an exit fail closed, never direct"):
          hermes.succeed("vpn egress olympus")
          leak_start("h1")
          hermes.succeed("systemctl restart vpn-egress-olympus.service")
          hermes.wait_until_succeeds(f"{curl} | grep -x 203.0.113.10")
          hermes.succeed("systemctl stop vpn-egress-olympus.service")
          out = hermes.execute(curl_dead)[1].strip()
          assert out == "", f"expected a dropped connection, got {out!r}"
          rc, out = hermes.execute("vpn status --short")
          assert rc == 1 and out.strip() == "blocked", (rc, out)
          assert json.loads(hermes.succeed("vpn status --json")) == {"text": "blocked", "state": "Critical"}
          hermes.succeed("ip rule show pref 5300 | grep .")
          hermes.succeed("ip route show table 2100 | grep blackhole")
          hermes.fail("ip route show table 2100 | grep 'default dev'")
          hermes.fail("test -e /run/vpn-egress")
          hermes.succeed("systemctl start vpn-egress-olympus.service")
          hermes.wait_until_succeeds(f"{curl} | grep -x 203.0.113.10")
          assert short(hermes) == "olympus", short(hermes)
          leaked = leak_stop("h1")
          assert not leaked, f"packets left eth1 for the probe: {leaked[:3]}"
          hermes.succeed("vpn egress direct")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.30", f"expected direct egress, got {out!r}"
          assert short(hermes) == "direct", short(hermes)
          hermes.fail("ip rule show | grep -E '^(5200|5300):'")

      with subtest("M1: overlapping vpn calls are serialised and never go direct"):
          hermes.succeed("vpn egress olympus")
          leak_start("m1")
          hermes.succeed("vpn egress hestia & vpn egress olympus & vpn egress hestia & vpn egress olympus & wait")
          active = [
              u for u in ["olympus", "hestia"]
              if hermes.execute(f"systemctl is-active --quiet vpn-egress-{u}.service")[0] == 0
          ]
          assert len(active) == 1, active
          assert short(hermes) == active[0], short(hermes)
          for fam in ["-4", "-6"]:
              assert hermes.succeed(f"ip {fam} rule show pref 5300 | wc -l").strip() == "1"
          leaked = leak_stop("m1")
          assert not leaked, f"packets left eth1 for the probe: {leaked[:3]}"
          hermes.succeed("vpn egress direct")

      with subtest("M2: a pushed on-link route cannot pull traffic around the tunnel"):
          hermes.succeed("vpn egress olympus")
          hermes.succeed("ip route add 198.51.100.0/24 dev eth1")
          hermes.fail("ip route show table 2150 | grep -F 198.51.100.0/24")
          leak_start("m2")
          out = hermes.succeed(curl).strip()
          assert out == "203.0.113.10", f"expected egress via olympus, got {out!r}"
          leaked = leak_stop("m2")
          assert not leaked, f"packets left eth1 for the probe: {leaked[:3]}"
          hermes.succeed("ip route del 198.51.100.0/24 dev eth1")
          hermes.succeed("vpn egress direct")

      with subtest("M3: mesh prefixes go over the mesh, or nowhere"):
          for mode in ["direct", "olympus"]:
              hermes.succeed(f"vpn egress {mode}")
              hermes.succeed("ip route add 10.100.0.2/32 via 203.0.113.1 dev eth1")
              hermes.succeed("ip -6 route add fdaa:e184:83f::2/128 dev eth1")
              assert "dev olympus" in hermes.succeed("ip route get 10.100.0.2")
              assert "dev olympus" in hermes.succeed("ip -6 route get fdaa:e184:83f::2")
              hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.2")
              hermes.succeed("ip route del 10.100.0.2/32 via 203.0.113.1 dev eth1")
              hermes.succeed("ip -6 route del fdaa:e184:83f::2/128 dev eth1")
          hermes.succeed("vpn egress direct")
          hermes.succeed("ip route add 10.100.0.2/32 via 203.0.113.1 dev eth1")
          hermes.succeed("systemctl stop wireguard-olympus.service")
          leak_start("m3", "10.100.0.2")
          hermes.fail("ping -c1 -W1 10.100.0.2")
          out = hermes.execute("ip route get 10.100.0.2 2>&1")[1]
          assert "eth1" not in out, out
          leaked = leak_stop("m3")
          assert not leaked, f"mesh traffic left eth1: {leaked[:3]}"
          hermes.succeed("ip route del 10.100.0.2/32 via 203.0.113.1 dev eth1")
          hermes.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.2")

      with subtest("L3: a mesh restart re-attaches only a unit that is still running"):
          hermes.succeed("echo vpn-egress-olympus > /run/vpn-egress")
          hermes.succeed("systemctl restart wireguard-olympus.service")
          hermes.wait_until_succeeds("ping -c1 -W2 10.100.0.1")
          hermes.fail("ip route show table 2100 | grep 'default dev'")
          hermes.succeed("rm /run/vpn-egress")

      with subtest("L4: a killed watcher leaves no stale !down behind"):
          hermes.succeed("vpn egress hestia")
          hestia.succeed("systemctl stop wireguard-olympus.service")
          hermes.wait_until_succeeds('test "$(vpn status --short)" = "hestia !down"', timeout=120)
          hermes.succeed("systemctl kill -s KILL vpn-egress-watch@vpn-egress-hestia.service")
          hestia.succeed("systemctl start wireguard-olympus.service")
          hermes.wait_until_succeeds(f"{curl} | grep -x 203.0.113.20", timeout=120)
          hermes.wait_until_succeeds('test "$(vpn status --short)" = hestia', timeout=120)
          hermes.sleep(watch_round)
          assert short(hermes) == "hestia", short(hermes)
          hermes.succeed("vpn egress direct")
    '';
}
