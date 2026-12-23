# Setrapla (ostt3) feature run on vulcanus: bring the kit and its supervisor back
# after a reboot or a crash [USER 2026-12-07].
#
# The scripts are kit state, not nix-managed: they live under /mnt/scratch/night
# and both units do nothing when their script is missing.
#   ostt-kit: bin/kit-ensure starts what is missing in tmux session "feat"
#     (pacer3, memwatch, watch, shuttle, replan-watch; pacer3 starts the
#     workers). Stop files there: STOP4, NO-KIT-RESTART.
#   ostt-sup: supervisor/ensure-sup.sh starts the supervising Claude session in
#     tmux session "sup" when it is gone. Stop file: supervisor/NO-RESTART.
# Both scripts start tmux in a scope of its own, so the sessions outlive the
# oneshot unit. Lingering for dk is on (common/implementer.nix).
{ pkgs, ... }:

let
  night = "/mnt/scratch/night";
  # login shell: the scripts need the user profile's PATH (tmux, cswap, claude)
  run = script: "${pkgs.bash}/bin/bash -lc ${script}";
  ensure =
    {
      description,
      script,
    }:
    {
      Unit = {
        Description = description;
        ConditionPathExists = script;
      };
      Service = {
        Type = "oneshot";
        ExecStart = run script;
      };
    };
  every =
    {
      description,
      boot,
      interval,
    }:
    {
      Unit.Description = description;
      Timer = {
        OnBootSec = boot;
        OnUnitActiveSec = interval;
        AccuracySec = "30s";
      };
      Install.WantedBy = [ "timers.target" ];
    };
in
{
  systemd.user.services.ostt-kit = ensure {
    description = "Setrapla kit: start what is missing in tmux session feat";
    script = "${night}/bin/kit-ensure";
  };
  systemd.user.timers.ostt-kit = every {
    description = "Check every 10 minutes that the Setrapla kit runs";
    boot = "2min";
    interval = "10min";
  };

  systemd.user.services.ostt-sup = ensure {
    description = "Setrapla supervisor: start tmux session sup if it is gone";
    script = "${night}/supervisor/ensure-sup.sh";
  };
  systemd.user.timers.ostt-sup = every {
    description = "Check every 5 minutes that the Setrapla supervisor session exists";
    boot = "3min";
    interval = "5min";
  };
}
