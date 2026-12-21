{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Thunderbird's UI from the stylix palette: the same theme add-on as Waterfox
  # (Thunderbird installs unsigned add-ons). lockPref, because a profile keeps
  # its own extensions.activeThemeID that a default pref would not override.
  mailTheme = pkgs.callPackage ./modules/theme/mozilla-theme.nix {
    palette = lib.genAttrs (map (i: "base0${lib.toHexString i}") (lib.range 0 15)) (
      n: config.lib.stylix.colors.withHashtag.${n}
    );
    polarity = if config.stylix.polarity == "light" then "light" else "dark";
  };
  thunderbird = pkgs.thunderbird.override {
    extraPolicies.ExtensionSettings.${mailTheme.addonId} = {
      installation_mode = "force_installed";
      install_url = "file://${mailTheme}/share/mozilla/extensions/{ec8030f7-c20a-464f-9b0e-13a3a9e97384}/${mailTheme.addonId}.xpi";
    };
    extraPrefs = ''
      lockPref("extensions.activeThemeID", "${mailTheme.addonId}");
    '';
  };
in
{
  # base.nix at this depth too: import depth sets list-merge order (systemPackages,
  # tmpfiles), so one level down would change the closure of every host
  imports = [
    ./base.nix
    ./common.nix
  ];

  # Desktop hosts inherit host.capabilities.binaryCachePush = true (role != "vps"),
  # so the nix-daemon uploads every build to the self-hosted attic cache. The push
  # wiring lives in common/common.nix; the server and its one-time bootstrap steps
  # are documented in common/modules/attic/default.nix.

  environment.systemPackages = with pkgs; [
    gparted
    kitty
    pavucontrol
    pamixer
    gtkgreet
    piper

    libreoffice
    thunderbird # themed, see the let above

    # droidcam
    droidcam
    v4l-utils
    android-tools
  ];

  # droidcam
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
  boot.kernelModules = [
    "v4l2loopback"
    "uinput"
    "snd_aloop"
  ];
  # exclusive_caps=1 makes the loopback advertise capture-only caps, without
  # which Firefox/Chromium filter it out of the camera list.
  boot.extraModprobeConfig = ''
    options v4l2loopback exclusive_caps=1 card_label="Droidcam"
  '';

  networking.firewall = {
    enable = true;
    checkReversePath = false;
  };

  # temp ports are opened with
  #   sudo iptables -I nixos-fw 1 -p tcp --dport 8000 -j nixos-fw-accept
  #   sudo systemctl restart firewall     # drops every ad-hoc rule
  host.firewall =
    let
      ranges = [
        {
          # wc3
          from = 6112;
          to = 6119;
        }
        {
          # kdeconnect
          from = 1714;
          to = 1764;
        }
      ];
      ports = [
        2350 # wc3
        23756
        5355 # LLMNR
      ];
    in
    {
      tcpPorts = ports;
      udpPorts = ports;
      tcpRanges = ranges;
      udpRanges = ranges;
    };

  # audio
  security.rtkit.enable = true;
  services.pulseaudio.enable = false;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    audio.enable = true;
  };

  # sway comes from home-manager, so nixpkgs' wayland-session module never
  # registers this service. Declaring it empty takes the generated stack, which
  # picks up pam_fprintd from services.fprintd (common/modules/fingerprint);
  # an explicit `text` would override that stack wholesale.
  security.pam.services.swaylock = { };

  # A polkit agent for the sway session: without one no prompt can appear for
  # a program without a terminal (agora's restart button, its Q453, Q470).
  security.soteria.enable = true;

  services.greetd = {
    enable = true;
    settings = rec {
      initial_session = {
        command = "bash -l -c sway";
        user = "dk";
      };
      default_session = initial_session;
    };
  };

  programs.dconf.enable = true;

  # Writes icon-theme.cache into the system and per-user profiles (the latter
  # inherits system.path's postBuild). Without it GTK stats every icon dir on
  # each start: ~100 ms per cold ghostty. The default follows xserver.enable.
  gtk.iconCache.enable = true;

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-wlr
      xdg-desktop-portal-gtk
    ];
    wlr.enable = true;
    wlr.settings = {
      screencast = {
        chooser_type = "simple";
        chooser_cmd = "${pkgs.slurp}/bin/slurp -f %o -or";
      };
    };
    config = {
      sway = {
        default = [ "gtk" ];
        "org.freedesktop.impl.portal.Screenshot" = [ "wlr" ];
        "org.freedesktop.impl.portal.ScreenCast" = [ "wlr" ];
      };
    };
  };

  programs.steam = {
    enable = true;
    protontricks.enable = true;
    extraCompatPackages = [ pkgs.steamtinkerlaunch ];
  };
  programs.gamemode.enable = true;
  programs.gamescope = {
    enable = true;
    capSysNice = false;
  };

  # gaming mouse
  services.ratbagd.enable = true;

  # printing
  services.printing.enable = true;
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  # mouse control
  programs.ydotool = {
    enable = true;
    group = "input";
  };

  services.udisks2.enable = true;

  # groups only the desktop hosts create: gamemode above, networkmanager from the
  # wifi module (hermes) or the host itself (hestia)
  users.users.dk.extraGroups = [
    "networkmanager"
    "gamemode"
  ];
}
