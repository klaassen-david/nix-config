{ config, lib, ... }:

let
  inherit (lib) mkOption types;

  portRange = types.submodule {
    options = {
      from = mkOption { type = types.port; };
      to = mkOption { type = types.port; };
    };
  };

  # How nvim renders each scheme: a nixvim colorscheme (with optional settings),
  # or "mini.base16" for stylix's own. The keys are what theme.base16 accepts.
  nvimThemes = {
    nord.plugin = "nord";
  };
in
{
  options.host = {
    hostName = mkOption {
      type = types.str;
      description = "host's hostname; source of truth for networking.hostName, mirrors the flake output name";
    };

    role = mkOption {
      type = types.enum [
        "vps"
        "laptop"
        "tower"
        "implementer"
      ];
      description = "coarse host class; seeds capability defaults and anchors assertions";
    };

    stateVersion = mkOption {
      type = types.str;
      description = "NixOS state version; defaults to system.stateVersion";
    };

    # A host outside the id_priv trust (decisions/implementer-host.md) names its own key.
    sshIdentity = mkOption {
      type = types.str;
      default = "~/.ssh/id_priv";
      description = "private key home-manager's ssh config offers to the fleet hosts";
    };

    keepGenerations = mkOption {
      type = types.ints.positive;
      default = 10;
      description = "system generations to retain; caps bootloader entries";
    };

    capabilities = {
      wifi = mkOption {
        type = types.bool;
        default = false;
      };
      bluetooth = mkOption {
        type = types.bool;
        default = false;
      };
      battery = mkOption {
        type = types.bool;
        default = false;
        description = "has a battery; gates powerctl widgets, charge-limit, power-profiles";
      };
      fingerprint = mkOption {
        type = types.bool;
        default = false;
      };
      chargeLimit = mkOption {
        type = types.bool;
        default = false;
        description = "Battery charge limit is settable without root: group-owned charge_control_end_threshold (common/modules/charge-limit)";
      };
      lid = mkOption {
        type = types.bool;
        default = false;
        description = "has a laptop lid; gates lid-close handling (e.g. wifi-keepalive suspend delay in modules/wifi)";
      };
      samba = mkOption {
        type = types.bool;
        default = false;
        description = "run the LAN Samba file share (smbd + wsdd discovery) for Windows interop";
      };
      wooting = mkOption {
        type = types.bool;
        default = false;
        description = "a Wooting keyboard is attached: udev rules giving the seat user its hidraw nodes, plus wootility (common/modules/wooting)";
      };
      wineGaming = mkOption {
        type = types.bool;
        default = false;
        description = "`wine-gaming`: umu-launcher + GE-Proton on a standalone prefix, outside Steam (common/modules/wine-gaming)";
      };
      sshServer = mkOption {
        type = types.bool;
        default = config.host.role != "vps";
        description = "key-only sshd started at boot, reachable only over the mesh and from the home LAN, stoppable by hand with `systemctl stop sshd` (common/modules/ssh-server); desktops only — headless.nix runs its own sshd instead";
      };
      binaryCachePush = mkOption {
        type = types.bool;
        default = config.host.role != "vps";
        description = "push every freshly built store path to the self-hosted attic cache (common/modules/attic); defaults on for non-server hosts, off for the vps that hosts the cache";
      };
      agora = mkOption {
        type = types.bool;
        default = config.host.role == "laptop" || config.host.role == "tower";
        description = "the agora overlay with its user unit, media keys and bar blocks (home-manager/modules/agora); defaults on for the desktop roles, desktop roles only";
      };
    };

    # Reasserted at every boot by common/modules/charge-limit. null leaves whatever
    # the EC kept, which means a panel toggle to 100 survives; setting it here makes
    # that toggle last only until the next boot.
    chargeLimitPercent = mkOption {
      type = types.nullOr (types.ints.between 1 100);
      default = null;
      description = "battery charge limit to apply at boot, in percent";
    };

    gpu = mkOption {
      type = types.enum [
        "nvidia"
        "amdgpu"
        "intel"
        "none"
      ];
      default = "none";
      description = "primary GPU vendor; selects videoDrivers, graphics extraPackages, kernel modules";
    };

    # Applied at boot by common/modules/nvidia-power-limit. Capping below the
    # card's factory limit trades a few percent of performance for smaller
    # transient spikes; null leaves whatever the card ships with.
    gpuPowerLimitWatts = mkOption {
      type = types.nullOr types.ints.positive;
      default = null;
      example = 280;
      description = "Nvidia board power limit to apply at boot, in watts; null keeps the card default";
    };

    # Units that dk may start/stop without sudo or a password. Unlike the rest of
    # the struct this is not set per host: each module appends the units it owns
    # (wireguard its wg-quick clients, ssh-server its sshd), and
    # common/modules/polkit-units turns the merged list into one polkit rule.
    userManagedUnits = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "sshd.service" ];
      description = "systemd units wheel may start/stop unprivileged (see common/modules/polkit-units)";
    };

    # single source of truth for reading the lid state. The /proc button path and
    # its token format are hardware-dependent, so the check lives per-host (set in
    # <host>/configuration.nix) rather than in shared code. Forwarded to
    # home-manager with the rest of the struct, so both the system lid handling
    # (modules/wifi) and user-session consumers (power-profile reconcile) call the
    # same script instead of re-deriving the grep.
    lid_state = mkOption {
      type = types.nullOr types.package;
      default = null;
      description = "executable that prints the lid state (open|closed)";
    };

    # only the primary connector ("mainDisplay") lives in the struct; the full monitor
    # topology stays in kanshi.nix, keyed by EDID, and drives tray/workspace via exec
    display.primary = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = ''primary output connector ("mainDisplay"), e.g. "DP-3" or "eDP-1"; null on headless hosts'';
    };

    display.startupWorkspace = mkOption {
      type = types.nullOr types.ints.positive;
      default = null;
      description = "workspace to focus once sway starts; null keeps sway's default";
    };

    # decisions/bar-net-device.md: unset, an exit host's bar shows the GRE relay
    network.device = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "wlp1s0";
      description = "interface the bar's network block shows; null lets i3status-rs pick the default route with the lowest metric";
    };

    # Which browser links open in, and which one sway starts at login
    # (home-manager/modules/browser). All of them stay installed either way;
    # this only moves the default.
    browser = mkOption {
      type = types.nullOr (types.enum [
        "zen"
        "firefox"
        "waterfox"
      ]);
      default = if config.host.role == "vps" then null else "zen";
      description = "default web browser; drives the xdg http/html handler and the sway startup entry";
    };

    # One authority for the xkb setup. The comma lists are sway's native format
    # and go in verbatim; single-layout consumers (console/XWayland via
    # services.xserver.xkb, home.keyboard) take the first entry.
    keyboard = {
      layout = mkOption {
        type = types.str;
        default = "gb,de_ccedilla,us";
        description = "xkb layout list, comma-separated";
      };
      variant = mkOption {
        type = types.str;
        default = ",,dvorak";
        description = "xkb variant per layout, comma-separated, empty entries allowed";
      };
      options = mkOption {
        type = types.str;
        # No grp:* toggle: Win+Space is a sway binding (../home-manager/modules/sway),
        # because sway forwards keymap-level group keys to the focused client.
        default = "caps:escape_shifted_capslock";
        description = "xkb options list";
      };
    };

    theme = {
      base16 = mkOption {
        type = types.enum (lib.attrNames nvimThemes);
        default = "nord";
        description = "base16 scheme name; feeds the stylix idea + bar colors";
      };
      nvim = mkOption {
        type = types.attrs;
        readOnly = true;
        default = nvimThemes.${config.host.theme.base16};
        description = "nvim rendering of the scheme, from nvimThemes";
      };
      opacity = mkOption {
        type = types.numbers.between 0.0 1.0;
        default = 1.0;
      };
      wallpaper = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "video/image mpvpaper loops on display.primary; null runs no mpvpaper";
      };
    };

    # Extra ports to accept, on top of whatever the service modules open through
    # their own `openFirewall`. Like userManagedUnits above this is a merge point
    # rather than a per-host literal — listOf concatenates across definitions, so a
    # base (desktop.nix) and a host can each contribute — and the config block below
    # renders all four lists into networking.firewall. TCP and UDP stay separate
    # lists: anything speaking both gets listed twice, which is the price of being
    # able to open only one.
    firewall = {
      tcpPorts = mkOption {
        type = types.listOf types.port;
        default = [ ];
        example = [ 5355 ];
        description = "extra TCP ports to accept on all interfaces";
      };
      udpPorts = mkOption {
        type = types.listOf types.port;
        default = [ ];
        example = [ 5355 ];
        description = "extra UDP ports to accept on all interfaces";
      };
      tcpRanges = mkOption {
        type = types.listOf portRange;
        default = [ ];
        example = [
          {
            from = 1714;
            to = 1764;
          }
        ];
        description = "extra TCP port ranges to accept on all interfaces";
      };
      udpRanges = mkOption {
        type = types.listOf portRange;
        default = [ ];
        example = [
          {
            from = 1714;
            to = 1764;
          }
        ];
        description = "extra UDP port ranges to accept on all interfaces";
      };
      # Accepted on the mesh interface (`olympus`) only: mesh hosts and phones
      # with `vpn-phone … hosts on`. Relayed exit traffic stays shut out by vpn-exit.
      mesh.tcpRanges = mkOption {
        type = types.listOf portRange;
        # dev servers
        default = [
          {
            from = 9000;
            to = 9099;
          }
        ];
        description = "TCP port ranges to accept on the WireGuard mesh interface only";
      };
    };

    # TLS material for the public vhosts (common/modules/acme). Off by default:
    # only the vps terminates TLS. Flipping it back is the rollback path from
    # ACME to the static ssl-fullchain/ssl-key pair.
    tls.acme = mkOption {
      type = types.bool;
      default = false;
      description = "renew the shared cert with ACME/HTTP-01 instead of reading the static ssl-fullchain/ssl-key secrets";
    };

    # Backup fleet: the host listing sources here owns the restic repository and
    # pulls each of them into it. The serving end is not a setting — a source is
    # exposed by the host that runs the service holding it. Everything about the
    # repository itself — path, retention, check schedule, failure alerts —
    # belongs to common/modules/backup, not here.
    backup.pull = mkOption {
      type = types.listOf (
        types.enum [
          "mail"
          "orch-state"
        ]
      );
      default = [ ];
      example = [ "mail" ];
      description = "sources pulled into this host's restic repository; a non-empty list makes this host the repository owner";
    };

    # opt-in diagnostics for hard lockups: a GPU/kernel freeze flushes nothing to
    # the journal, so this turns the hang into a panic that dumps dmesg to pstore
    # (EFI NVRAM, survives a power-cycle) and arms the hardware watchdog. See
    # common/modules/crash-capture.
    debug.crashCapture = mkOption {
      type = types.bool;
      default = false;
      description = "capture kernel dmesg to pstore on a hard lockup (panic-on-hang) and arm the hardware watchdog; for diagnosing GPU/kernel freezes";
    };
  };

  config = {
    # the struct is the source of truth: hostName mirrors the flake output name and
    # stateVersion replaces the duplicated per-host block, so derive both downstream
    networking.hostName = config.host.hostName;
    system.stateVersion = config.host.stateVersion;

    # the struct's port lists, rendered once for every host; `enable` and
    # `checkReversePath` stay with the bases, which disagree about the latter
    networking.firewall = {
      allowedTCPPorts = config.host.firewall.tcpPorts;
      allowedUDPPorts = config.host.firewall.udpPorts;
      allowedTCPPortRanges = config.host.firewall.tcpRanges;
      allowedUDPPortRanges = config.host.firewall.udpRanges;
      interfaces.olympus.allowedTCPPortRanges = config.host.firewall.mesh.tcpRanges;
    };

    assertions = [
      {
        assertion = config.host.capabilities.battery -> config.host.role == "laptop";
        message = ''host.capabilities.battery only makes sense when host.role = "laptop"'';
      }
      {
        assertion = config.host.chargeLimitPercent != null -> config.host.capabilities.chargeLimit;
        message = "host.chargeLimitPercent needs host.capabilities.chargeLimit (common/modules/charge-limit applies it)";
      }
      {
        assertion = config.host.capabilities.lid -> config.host.role == "laptop";
        message = ''host.capabilities.lid only makes sense when host.role = "laptop"'';
      }
      {
        assertion = config.host.capabilities.lid -> config.host.lid_state != null;
        message = "host.lid_state must be set when host.capabilities.lid is true";
      }
      {
        # headless.nix already runs its own sshd; a second definition would clash
        assertion = config.host.capabilities.sshServer -> config.host.role != "vps";
        message = ''host.capabilities.sshServer is incompatible with host.role = "vps" (headless.nix runs a permanent sshd)'';
      }
      {
        assertion = !(config.host.role == "vps" && config.host.gpu != "none");
        message = ''host.role = "vps" implies host.gpu = "none"'';
      }
      {
        assertion = config.host.gpuPowerLimitWatts != null -> config.host.gpu == "nvidia";
        message = ''host.gpuPowerLimitWatts needs host.gpu = "nvidia" (common/modules/nvidia-power-limit applies it)'';
      }
      {
        assertion =
          (config.host.role == "laptop" || config.host.role == "tower")
          -> config.host.display.primary != null;
        message = "host.display.primary must be set for laptop/tower roles";
      }
      {
        # only the bar reads it, in the desktop home-manager bundle
        assertion =
          config.host.network.device != null
          -> (config.host.role == "laptop" || config.host.role == "tower");
        message = "host.network.device needs a laptop/tower role (home-manager/modules/sway/i3status-rust)";
      }
      {
        assertion =
          (config.host.role == "laptop" || config.host.role == "tower")
          -> config.host.browser != null;
        message = "host.browser must be set for laptop/tower roles";
      }
      {
        # its module lives in the desktop home-manager bundle only
        assertion =
          config.host.capabilities.agora -> (config.host.role == "laptop" || config.host.role == "tower");
        message = "host.capabilities.agora needs a laptop/tower role (home-manager/modules/desktop)";
      }
    ];

    # forward the evaluated struct to home-manager modules as the `host` arg
    # (the flake no longer passes the hostname string, so this is the sole `host`)
    home-manager.extraSpecialArgs = {
      inherit (config) host;
    };
  };
}
