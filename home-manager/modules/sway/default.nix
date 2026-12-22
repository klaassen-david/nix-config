{
  config,
  host,
  pkgs,
  lib,
  defaultBrowser,
  options,
  ...
}:

let
  sessionVariables = {
    MOZ_ENABLE_WAYLAND = "1";
    XDG_CURRENT_DESKTOP = "sway";
    XDG_SESSION_TYPE = "wayland";
    QT_QPA_PLATFORM = "wayland";
    GDK_BACKEND = "wayland";
  }
  # If the vulkan renderer stops finding the nvidia ICD or picks the wrong card,
  # the historical fixes were pointing LD_LIBRARY_PATH / VK_ICD_FILENAMES at
  # /run/opengl-driver and pinning WLR_DRM_DEVICES to the nvidia card's
  # /dev/dri/by-path node.
  // lib.optionalAttrs (host.gpu == "nvidia") {
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    WLR_RENDERER = "vulkan";
    WLR_NO_HARDWARE_CURSORS = "1";
    NIXOS_OZONE_WL = "1";
  };
in
{
  imports = [
    ../browser # defaultBrowser: which browser the startup entry launches
    ./kanshi.nix
    ./i3status-rust
  ];

  wayland.windowManager.sway = {
    enable = true;

    wrapperFeatures.gtk = true;
    swaynag.enable = true;
    extraOptions = lib.optional (host.gpu == "nvidia") "--unsupported-gpu";
    # sway -C needs a renderer, and the build sandbox has no DRM FD to make one
    checkConfig = false;
    extraSessionCommands = lib.concatStrings (
      lib.mapAttrsToList (n: v: "export ${n}=${v}\n") sessionVariables
    );
    # also into the user manager, for apps it starts (the ghostty service).
    # Each name once: systemd refuses a list that names one twice, and then
    # none arrives (soteria needs XDG_SESSION_ID).
    systemd.variables = lib.unique (
      options.wayland.windowManager.sway.systemd.variables.default ++ lib.attrNames sessionVariables
    );

    config =
      let
        modifier = "Mod1";
        # Own app-<name>-*.scope per launch, so power logging can attribute by cgroup
        appScope = lib.getExe (
          pkgs.writeShellApplication {
            name = "app-scope";
            runtimeInputs = [ pkgs.systemd ];
            text = ''
              name=$(systemd-escape -- "$(basename -- "$1")")
              exec systemd-run --user --scope --collect --quiet --slice=app.slice \
                --unit="app-$name-$$-$RANDOM" -- "$@"
            '';
          }
        );
        # Blank every output until the next input; swayidle exits on resume.
        screenOff = lib.getExe (
          pkgs.writeShellApplication {
            name = "screen-off";
            runtimeInputs = [ pkgs.swayidle ];
            text = ''
              exec swayidle -w \
                timeout 1 'swaymsg "output * power off"' \
                resume "swaymsg 'output * power on'; kill $$"
            '';
          }
        );
        # Media keys: agora picks the player itself (no playerctld, ../agora);
        # its action ids carry playerctl's verbs. Volume stays with swayosd.
        player =
          verb: if host.capabilities.agora then "exec agora run media.${verb}" else "exec playerctl ${verb}";
        # Display keys: agora owns the gamma tables and the backlight where it
        # runs (no wl-gammarelay-rs there); one step is `[display] step`, 5 %
        display =
          action: other: if host.capabilities.agora then "exec agora run display.${action}" else other;
      in
      {
        terminal = "ghostty-window"; # ../ghostty
        inherit modifier;
        menu = "tofi-run | xargs swaymsg exec -- ${appScope}";
        startup =
          [
            { command = "${appScope} ${defaultBrowser.command}"; }
          ]
          ++ lib.optional (host.display.startupWorkspace != null) {
            command = "swaymsg workspace number ${toString host.display.startupWorkspace}";
          };

        input = {
          "type:keyboard" = {
            xkb_layout = host.keyboard.layout;
            xkb_variant = host.keyboard.variant;
            xkb_options = host.keyboard.options;
            repeat_rate = "45";
            repeat_delay = "500";
          };
          "type:touchpad" = {
            natural_scroll = "enabled";
            scroll_factor = "0.5";
            scroll_method = "two_finger";
            pointer_accel = "0.4";
            clickfinger_button_map = "lrm";
            tap_button_map = "lrm";
            tap = "enabled";
            drag = "disabled";
          };
        };

        window = {
          border = 0;
          hideEdgeBorders = "smart";
          titlebar = false;
        };

        bars = [ ];
        keybindings = lib.mkOptionDefault (
          {
            "XF86AudioMute" = "exec swayosd-client --output-volume mute-toggle";
            "XF86AudioRaiseVolume" = "exec swayosd-client --output-volume raise";
            "XF86AudioLowerVolume" = "exec swayosd-client --output-volume lower";
            "XF86AudioPlay" = player "play-pause";
            "XF86AudioPause" = player "play-pause";
            "XF86AudioPrev" = player "previous";
            "XF86AudioNext" = player "next";
            "XF86MonBrightnessDown" = display "backlight-down" "exec brightnessctl set 5%-";
            "XF86MonBrightnessUp" = display "backlight-up" "exec brightnessctl set 5%+";
            "Ctrl+XF86MonBrightnessDown" =
              display "warmer" "exec busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n -5000";
            "Ctrl+XF86MonBrightnessUp" =
              display "cooler" "exec busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n +5000";
            "Shift+XF86MonBrightnessDown" =
              display "dimmer" "exec busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateBrightness d -0.1";
            "Shift+XF86MonBrightnessUp" =
              display "brighter" "exec busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateBrightness d +0.1";
            "${modifier}+p" = "exec grimshot copy area";
            "${modifier}+shift+p" = "exec grimshot copy screen";
            "${modifier}+ctrl+p" = "exec grimshot copy window";
            # Layout switch as a binding, so sway swallows the key; --locked keeps it in swaylock.
            "--to-code --locked Mod4+space" = "input type:keyboard xkb_switch_layout next";
          }
          # The Framework 16's F9 (without Fn) sends Super+P. --to-code: under
          # dvorak that keycode is `l`.
          // lib.optionalAttrs (host.role == "laptop") {
            "--to-code Mod4+p" = display "screen-off" "exec ${screenOff}";
          }
          # `[quick] toggle_sway_key` and `sway_key` in ~/.config/agora/agora.toml must name these keys.
          # --no-repeat: sway 1.12 runs freed bindings when one is unbound during its key repeat.
          # Mod1+n is the notification key: agora's center where it runs, else swaync.
          // (
            if host.capabilities.agora then
              {
                "--no-repeat Mod1+m" = "exec agora toggle";
                "--no-repeat Mod1+n" = "exec agora toggle --panel notifications";
                "--no-repeat Mod1+Shift+n" = "exec agora quick";
              }
            else
              { "${modifier}+n" = "exec swaync-client -t -sw"; }
          )
        );
      };

    extraConfig = lib.mkOrder 1000 (
      let
        common = ''
          include /etc/sway/config.d/*

          # XDG
          exec systemctl --user set-environment XDG_CURRENT_DESKTOP=sway

          exec systemctl --user import-environment DISPLAY \
            SWAYSOCK \
            WAYLAND_DISPLAY \
            XDG_CURRENT_DESKTOP

          exec hash dbus-update-activation-environment 2>/dev/null && \
            dbus-update-activation-environment --systemd DISPLAY \
              SWAYSOCK \
              XDG_CURRENT_DESKTOP=sway \
              WAYLAND_DISPLAY
        '';
        # workspace->output pinning moved to kanshi profile exec (topology-dependent);
        # lid handling stays here (laptop input behavior, not display topology)
        # On battery hosts the lid bindswitch also pokes power-profile-reconcile
        # (sway sees lid events reliably); reconcile reads the authoritative state,
        # so running it on both edges — and on --reload — is fine.
        lidReconcile = lib.optionalString host.capabilities.battery ", exec power-profile-reconcile";
        hostSpecific =
          if host.role == "laptop" then
            ''
              bindswitch --reload --locked lid:on output ${host.display.primary} disable${lidReconcile}
              bindswitch --reload --locked lid:off output ${host.display.primary} enable${lidReconcile}
            ''
          else
            "";
      in
      common + hostSpecific
    );

  };

  # German with AltGr+c = ç/Ç (de has ¢/©) and AltGr+i = ï/Ï (de has →/ı);
  # libxkbcommon reads $XDG_CONFIG_HOME/xkb before the system tree. Named in host.keyboard.layout; reload sway to pick up edits.
  xdg.configFile."xkb/symbols/de_ccedilla".text = ''
    default partial alphanumeric_keys
    xkb_symbols "basic" {
      include "de(basic)"
      name[Group1] = "German (ç)";
      key <AB03> { [ c, C, ccedilla, Ccedilla ] };
      key <AD08> { [ i, I, idiaeresis, Idiaeresis ] };
    };
  '';

  # home-manager's hook builds the socket path from `pgrep -x sway`, which is
  # no path while a second sway runs (a headless one, waterfox/preview.sh), and
  # then skips the reload without a word. Reload every sway that reads this
  # config: one started without -c.
  xdg.configFile."sway/config".onChange = lib.mkForce ''
    for pid in $(${pkgs.procps}/bin/pgrep --uid "$UID" -x sway || true); do
      if ${pkgs.coreutils}/bin/tr '\0' '\n' < "/proc/$pid/cmdline" \
        | ${pkgs.gnugrep}/bin/grep -qE -e '^(-c|--config)'; then
        continue
      fi
      sock="''${XDG_RUNTIME_DIR:-/run/user/$UID}/sway-ipc.$UID.$pid.sock"
      if [ -S "$sock" ]; then
        ${config.wayland.windowManager.sway.package}/bin/swaymsg -s "$sock" reload || true
      fi
    done
  '';

  # with agora, agora picks the player for the media keys
  services.playerctld.enable = !host.capabilities.agora;

  home.packages =
    with pkgs;
    [
      slurp
      sway-contrib.grimshot
      wl-clipboard
      brightnessctl
    ]
    ++ lib.optional (!host.capabilities.agora) wl-gammarelay-rs
    ++ [ nwg-displays ]
    ++ lib.optional (!host.capabilities.agora) swaynotificationcenter;

  programs.tofi = {
    enable = true;
    settings = {
      output = host.display.primary;
      matching-algorithm = "fuzzy";
      width = "100%";
      height = "100%";
      padding-left = "35%";
      padding-top = "35%";
      result-spacing = 25;
      num-results = 5;
      # font and colours from stylix's tofi target; these keep the borderless,
      # translucent full-screen overlay and the hand-tuned size (stylix would
      # use its 10pt popup size)
      font-size = lib.mkForce 24;
      # no boxes behind the text: stylix gives prompt, input and results an
      # opaque base00 background, which shows on the translucent overlay
      prompt-background = lib.mkForce "#00000000";
      input-background = lib.mkForce "#00000000";
      default-result-background = lib.mkForce "#00000000";
      selection-background = lib.mkForce "#00000000";
      border-width = lib.mkForce 0;
      outline-width = lib.mkForce 0;
      background-color = lib.mkForce "${config.lib.stylix.colors.withHashtag.base00}AA";
    };
  };

  programs.mpv.enable = true;
  programs.mpvpaper.enable = host.theme.wallpaper != null;
  xdg.configFile."mpvpaper/pauselist" = lib.mkIf (host.theme.wallpaper != null) { text = ""; };
  xdg.configFile."mpvpaper/stoplist" = lib.mkIf (host.theme.wallpaper != null) { text = ""; };
  # a service, not a startup exec, so a switch starts/stops it with the wallpaper
  systemd.user.services.mpvpaper = lib.mkIf (host.theme.wallpaper != null) {
    Unit = {
      Description = "Video wallpaper on ${host.display.primary}";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    Service = {
      ExecStart = ''${lib.getExe config.programs.mpvpaper.package} ${host.display.primary} ${host.theme.wallpaper} --mpv-options "loop"'';
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # the Ctrl/Shift+brightness keybindings call it over the session bus; agora
  # holds the gamma tables where it runs, and a table has one owner
  systemd.user.services.wl-gammarelay = lib.mkIf (!host.capabilities.agora) {
    Unit = {
      Description = "Display temperature and brightness over D-Bus";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    Service = {
      Type = "dbus";
      BusName = "rs.wl-gammarelay";
      ExecStart = "${lib.getExe pkgs.wl-gammarelay-rs} run";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # agora is the notification server where it runs (../agora)
  services.swaync.enable = !host.capabilities.agora;

  services.swayosd = {
    enable = true;
    # stylix has no swayosd target: swayosd's default layout, palette colours
    stylePath =
      let
        c = config.lib.stylix.colors.withHashtag;
      in
      pkgs.writeText "swayosd.css" ''
        window#osd {
          border-radius: 999px;
          border: none;
          background: alpha(${c.base00}, 0.9);
        }
        window#osd #container { margin: 16px; }
        window#osd image, window#osd label { color: ${c.base05}; }
        window#osd progressbar:disabled, window#osd image:disabled { opacity: 0.5; }
        window#osd progressbar, window#osd segmentedprogress {
          min-height: 6px;
          border-radius: 999px;
          background: transparent;
          border: none;
        }
        window#osd trough, window#osd segment {
          min-height: inherit;
          border-radius: inherit;
          border: none;
          background: alpha(${c.base05}, 0.3);
        }
        window#osd progress, window#osd segment.active {
          min-height: inherit;
          border-radius: inherit;
          border: none;
          background: ${c.base0D};
        }
      '';
  };
}
