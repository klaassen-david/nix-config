{
  config,
  pkgs,
  lib,
  ...
}:

let
  ghostty = config.programs.ghostty.package;

  # A window from the running instance over D-Bus: ~70 ms, against ~140 ms for a
  # `ghostty` client and ~335 ms for `ghostty -e` (decisions/ghostty-startup.md).
  # The command gets the service's environment, so claude.nvim keeps `ghostty -e`.
  #   ghostty-window [cmd args…]   cmd runs in the caller's $PWD
  ghosttyWindow = pkgs.writeShellApplication {
    name = "ghostty-window";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      call() {
        busctl --user call com.mitchellh.ghostty /com/mitchellh/ghostty \
          org.gtk.Actions Activate 'sava{sv}' -- "$@" 0
      }
      if [ $# -eq 0 ]; then
        call new-window 0 && exit
        exec ${lib.getExe ghostty}
      fi
      call new-window-command 1 as $(($# + 2)) "--working-directory=$PWD" -e "$@" && exit
      exec ${lib.getExe ghostty} -e "$@"
    '';
  };
in
{
  programs.ghostty = {
    enable = true;
    enableBashIntegration = true;
    enableFishIntegration = true;
    settings = {
      # font, size, colours and background-opacity come from stylix
      # (host.theme.opacity, common/modules/theme)
      gtk-tabs-location = "hidden";
      keybind = [
        "ctrl+shift+w=unbind"
        # default toggle_fullscreen; alt+f does that too
        "ctrl+enter=unbind"
      ];
    };
  };

  home.packages = [ ghosttyWindow ];

  # The instance runs from login and outlives its last window. The quit flag is
  # on ExecStart, not in settings, so a separate `ghostty -e` still quits.
  # bash -l gives windows the /etc/profile and hm-session-vars that sway has.
  xdg.configFile."systemd/user/graphical-session.target.wants/app-com.mitchellh.ghostty.service".source =
    "${ghostty}/share/systemd/user/app-com.mitchellh.ghostty.service";
  xdg.configFile."systemd/user/app-com.mitchellh.ghostty.service.d/keep-running.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=${pkgs.bashInteractive}/bin/bash -l -c 'exec ${lib.getExe ghostty} --gtk-single-instance=true --initial-window=false --quit-after-last-window-closed=false'
  '';

  # Every surface gets its own transient scope (linux-cgroup = single-instance),
  # and DefaultOOMPolicy=stop tears the whole scope down when the kernel
  # OOM-kills one process in it — losing the terminal because claude-code grew.
  # systemd searches the dash-truncated prefix dir, so this covers every
  # app-ghostty-surface-transient-<pid>.scope.
  xdg.configFile."systemd/user/app-ghostty-surface-transient-.scope.d/oom.conf".text = ''
    [Scope]
    OOMPolicy=continue
  '';
}
