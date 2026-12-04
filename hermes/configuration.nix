{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ../common/desktop.nix
    ../common/modules/power-log
    ../common/modules/hibernate-console
    ../common/modules/backup
    ../common/modules/mail-backup
  ];

  powerManagement.enable = true;

  host = {
    hostName = "hermes";
    role = "laptop";
    stateVersion = "25.05";
    gpu = "amdgpu";
    display.primary = "eDP-1";
    network.device = "wlp1s0";
    browser = "waterfox";
    theme.opacity = 0.8; # terminal (stylix opacity.terminal)
    capabilities = {
      wifi = true;
      bluetooth = true;
      battery = true;
      fingerprint = true;
      chargeLimit = true;
      lid = true;
      agora = true;
    };
    chargeLimitPercent = 60;
    # second restic repo of the fleet: pulls mail from olympus on its own;
    # ../common/modules/backup. orch-state is archived (decisions/orch-state-backup.md)
    backup.pull = [ "mail" ];
    # 2026-10-06: PID 1 died during shutdown (pstore: panic in do_exit); the
    # journal's last 5 minutes, sway crash included, never reached disk.
    debug.crashCapture = true;

    # LID0/state is confirmed present on the Framework 16; the token is "open"/"closed".
    lid_state = pkgs.writeShellScript "lid-state" ''
      if ${pkgs.gnugrep}/bin/grep -qi closed /proc/acpi/button/lid/*/state 2>/dev/null; then
        echo closed
      else
        echo open
      fi
    '';
  };

  # Bootloader
  boot.loader = {
    systemd-boot.enable = true;
    systemd-boot.configurationLimit = config.host.keepGenerations;
    efi.canTouchEfiVariables = true;
  };

  # Hibernation swapfile (decisions/hibernate-swapfile.md). No resume=/resume_offset=:
  # systemd-sleep records device+offset in the HibernateLocation EFI variable and the
  # initrd resumes from it. Priority 1: hibernate picks the highest-priority non-zram
  # swap (beats the 8.8 GiB partition at -2); zram (5) still fills first.
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 32 * 1024;
      priority = 1;
    }
  ];
  # Power off fully after writing the image: the default `platform` (ACPI S4)
  # leaves wake sources armed, and a keypress resumed it.
  systemd.sleep.settings.Sleep.HibernateMode = "shutdown";
  # No HibernateDelaySec: nothing hibernates on its own, lid close plain-suspends
  # (common/modules/wifi). Hibernation is `systemctl hibernate` by hand.

  boot.kernelModules = [ "ryzen_smu" ];
  # MT7922 (mt7921e): ASPM on this card costs latency and drops links.
  boot.extraModprobeConfig = "options mt7921e disable_aspm=1";
  boot.initrd.kernelModules = [ "amdgpu" ];
  hardware = {
    graphics.enable = true;
  };
  services.xserver.videoDrivers = [ "amdgpu" ];

  # bluetooth
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true;
        MultiProfile = "multiple";
      };
    };
  };
  services.blueman.enable = true;
  users.users.dk.extraGroups = [ "bluetooth" ];
  services.pipewire = {
    wireplumber.enable = true;
    wireplumber.extraConfig = {
      "10-bluetooth-policy" = {
        "wireplumber.settings" = {
          # Keep A2DP profile when in-ears connect; don't auto-switch to HFP/HSP
          "bluetooth.autoswitch-to-headset-profile" = false;
        };
      };
      "10-bluetooth" = {
        "monitor.bluez.properties" = {
          "bluez5.enable-sbc-xq" = true;
          "bluez5.enable-msbc" = true;
          "bluez5.enable-hw-volume" = true;
          "bluez5.roles" = [
            "a2dp_sink"
            "a2dp_source"
            "bap_sink"
            "bap_source"
            "hsp_hs"
            "hsp_ag"
            "hfp_hf"
            "hfp_ag"
          ];
          "bluez5.codecs" = [
            "sbc"
            "sbc_xq"
            "aac"
            "aptx"
            "aptx_hd"
            "ldac"
          ];
        };
      };
    };
  };

  environment.systemPackages =
    with pkgs;
    [
      calibre
      framework-tool
    ]
    # agora's media keys need neither playerctl nor playerctld
    ++ lib.optional (!config.host.capabilities.agora) playerctl;

  services.upower = {
    enable = true;
  };

  # Keyboard module's F10 (without Fn) is HID airplane mode (usage 0x100c6 →
  # KEY_RFKILL), which the kernel's rfkill-input acts on: it toggles every radio.
  # Mapped to nothing. F11 (Print) and F12 (KEY_CONFIG) have no binding anyway.
  services.udev.extraHwdb = ''
    evdev:input:b0003v32ACp*
     KEYBOARD_KEY_100c6=reserved
  '';

  services.fwupd.enable = true;
  systemd.services.fp-led-brightness = {
    description = "Set fingerprint LED brightness";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.framework-tool}/bin/framework_tool --fp-brightness 1";
    };
  };

  services.resolved.enable = true;
}
