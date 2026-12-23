{
  config,
  lib,
  pkgs,
  secretsPath,
  ...
}:

# ---------------------------------------------------------------------------
# restic repositories — the fleet's backup targets
# ---------------------------------------------------------------------------
# Every host whose `host.backup.pull` is non-empty (hestia, hermes) owns one
# local restic repository and pulls each source it lists into it on its own,
# so either copy survives losing the other host. This replaces the earlier
# single-repository rule [2026-10-12, decisions/orch-state-backup.md]: still
# one repository per host, never two, and every one configured alike. Each
# source writes with its own `--host`/`--tag`, and retention is applied per
# `--group-by host,tags` so one job can never evict another source's
# snapshots. Sources: mail (../mail-backup) and the agent harness's state
# (../orch-state-backup); adding another is an entry in `sources` below plus a
# module that streams it, not another repository — dedup is repository-wide,
# so overlapping data is stored once.
#
# Shared fate is the price: one password opens every snapshot in every repo,
# and repo-level damage hits all of that host's snapshots.
#
# Everything about the repositories is fixed here rather than exposed per
# host: path, retention and check schedule are the same on every owner. The
# host struct only names the sources.
#
# ---------------------------------------------------------------------------
# Verification — the two ways a backup lies
# ---------------------------------------------------------------------------
# A repository nobody reads back is a guess, and it fails silently in two
# independent ways, so `restic-check.timer` tests for both and exits non-zero
# on either:
#
#   1. the repository rots — `restic check` walks the structure, and
#      --read-data-subset re-hashes a random tenth of the pack files each run,
#      so about two thirds are re-read over 10 weekly runs. Deliberately *without*
#      --with-cache: trusting the local metadata cache is exactly what would
#      hide a damaged index.
#   2. a job stops running — an abandoned repository passes `check` forever.
#      Each source declares how stale it may get (`maxAgeDays`), and the check
#      fails once the newest snapshot carrying its tags is older than that.
#
# Failures are never left to the journal alone. Every backup unit carries
# `alertHook`, so a failure runs backup-alert@ — desktop notification (agora's
# own from the stamp where agora runs, `notify-send` elsewhere) plus a
# stamp file under alertDir, which the next successful run of that unit
# removes. The stamp is what survives a failure nobody was logged in for --
# nothing polls it, so `ls /var/lib/backup-alerts` is the standing record.
# This is not optional and has no off switch: an alert you can disable per host
# is how a repository goes quietly stale.
#
# A success leaves a stamp too: stampDir/<unit> holds the time of the last run
# that really saved a snapshot (or passed the check). The alert stamp cannot
# say that -- a run that only skips (orch-state with its node off) clears it.
# agora's health cell reads both folders (its `[health]` tables).
#
# ---------------------------------------------------------------------------
# One-time bootstrap
# ---------------------------------------------------------------------------
# The repository password is an agenix secret you must create before the first
# deploy; nothing can decrypt an existing repo without it, so store it where it
# survives losing this host (it is not in the repo it protects):
#
#   1. cd secrets && agenix -e restic-repo-pass.age   # one line, the passphrase
#   2. git add -N secrets/restic-repo-pass.age        # or the flake won't see it
#
# `restic init` itself is not manual: the backup jobs create the repository on
# their first run if it does not exist yet.

let
  pull = config.host.backup.pull;
  enabled = pull != [ ];

  repository = "/var/backup/restic";
  # restic derives its cache from $XDG_CACHE_HOME or $HOME and systemd sets
  # neither for a root service, so the cache dir has to be named explicitly or
  # every command that opens the repository aborts.
  cacheDir = "/var/cache/restic";
  alertDir = "/var/lib/backup-alerts";
  stampDir = "/var/lib/backup-stamps";

  # A script line for a backup job, placed right after its real success.
  stamp = unit: "date -Is > ${stampDir}/${unit}";

  retention = [
    "--keep-daily=7"
    "--keep-weekly=5"
    "--keep-monthly=12"
  ];

  # Where each pullable source lands in the repository, and how stale it may
  # get before the check calls it a failure. ../mail-backup consumes `flags`
  # for the write, so the writer and the freshness check cannot disagree about
  # the tag. mail: the pull needs a boot (OnBootSec) or a week of uptime to
  # fire, so a fortnight is the first age that is not just a quiet stretch.
  # `retention` defaults to the top-level list. orch-state
  # (../orch-state-backup): hourly and Persistent; three days is a source or a
  # puller cut off, not a quiet stretch. It keeps only the last two snapshots
  # [USER 2026-10-12]: a restore reaches back about two hours, no further.
  # orch-state is archived [USER 2026-12-08]: no host pulls it, the entry stays
  # for the flags its remaining snapshots carry.
  sources = {
    mail = {
      flags = "--host olympus --tag mail";
      maxAgeDays = 14;
    };
    orch-state = {
      flags = "--host hestia --tag orch-state";
      maxAgeDays = 3;
      retention = [ "--keep-last=2" ];
    };
  };

  env = ''
    export RESTIC_REPOSITORY=${repository}
    export RESTIC_PASSWORD_FILE=${config.age.secrets.restic-repo-pass.path or ""}
    export RESTIC_CACHE_DIR=${cacheDir}
  '';

  # Merged into every backup unit (`lib.mkMerge [ backupRepo.alertHook {...} ]`):
  # a failure raises that unit's stamp, its next success clears it. %n/%N are
  # expanded by systemd, so one attrset serves every job. RequiresMountsFor: where
  # the repo has its own disk (hestia), a missing mount must fail the job, not
  # `restic init` a fresh repo on the root disk underneath it.
  alertHook = {
    unitConfig.RequiresMountsFor = [ repository ];
    onFailure = [ "backup-alert@%n.service" ];
    serviceConfig.ExecStartPost = "-${pkgs.coreutils}/bin/rm -f ${alertDir}/%N";
  };

  alert = pkgs.writeShellApplication {
    name = "backup-alert";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
      pkgs.util-linux
    ];
    text = ''
      unit="''${1:?usage: backup-alert <unit>}"

      date -Is > "${alertDir}/''${unit%.service}"

      echo "$unit failed; last lines:" >&2
      journalctl -u "$unit" -n 20 --no-pager >&2 || true

    ''
    # Where agora runs, its health cell reads the stamp and sends the note
    # itself (with a restart button): a second one from here would double it.
    + lib.optionalString (!config.host.capabilities.agora) ''
      # Best effort — this only lands while dk has a session running a
      # notification daemon. The stamp above is the part that keeps working
      # when the machine backed up unattended.
      bus="/run/user/$(id -u dk)/bus"
      if [ -S "$bus" ]; then
        runuser -u dk -- env "DBUS_SESSION_BUS_ADDRESS=unix:path=$bus" \
          ${pkgs.libnotify}/bin/notify-send -u critical -a backup \
          "Backup failed" "$unit — systemctl status $unit" || true
      fi
    '';
  };

  freshnessChecks = lib.concatMapStrings (
    name:
    let
      s = sources.${name};
    in
    ''

      latest=$(restic snapshots --json --latest 1 ${s.flags} | jq -r '.[0].time // empty' || true)
      if [ -z "$latest" ]; then
        echo "${name}: no snapshot at all (${s.flags})" >&2
        fail=1
      else
        age=$(( ( $(date +%s) - $(date -d "$latest" +%s) ) / 86400 ))
        if [ "$age" -gt ${toString s.maxAgeDays} ]; then
          echo "${name}: newest snapshot is ''${age}d old, over the ${toString s.maxAgeDays}d limit" >&2
          fail=1
        else
          echo "${name}: newest snapshot ''${age}d old"
        fi
      fi
    ''
  ) pull;

  checkScript = pkgs.writeShellApplication {
    name = "restic-check-run";
    runtimeInputs = [
      pkgs.restic
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      ${env}
      fail=0

      # --retry-lock rather than failing outright: this can collide with a
      # backup started 30 min into the same boot, which is not a fault.
      if ! restic check --retry-lock=15m --read-data-subset=10%; then
        echo "restic check reported repository damage" >&2
        fail=1
      fi
      ${freshnessChecks}
      [ "$fail" -ne 0 ] || ${stamp "restic-check"}
      exit "$fail"
    '';
  };
in
{
  config = lib.mkMerge [
    # Exported unconditionally: ../mail-backup takes this arg and is imported on
    # olympus too, where the repository itself is not enabled.
    {
      _module.args.backupRepo = {
        inherit
          env
          sources
          retention
          alertHook
          stamp
          ;
      };
    }

    (lib.mkIf enabled {
      age.secrets.restic-repo-pass = {
        file = "${secretsPath}/restic-repo-pass.age";
        mode = "0400";
      };

      systemd.tmpfiles.rules = [
        # 0700 root: snapshot contents are as sensitive as the mail they hold
        "d ${repository} 0700 root root -"
        # unit names and timestamps only — readable without root
        "d ${alertDir} 0755 root root -"
        "d ${stampDir} 0755 root root -"
      ];

      systemd.services."backup-alert@" = {
        description = "Announce the failed backup unit %i";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe alert} %i";
        };
      };

      systemd.services.restic-check = lib.mkMerge [
        alertHook
        {
          description = "Verify the restic repository and the age of its snapshots";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe checkScript;
            # re-hashing pack files is heavy and never urgent
            IOSchedulingClass = "idle";
            Nice = 10;
          };
        }
      ];

      # Persistent: the repository host is off half the time, so a weekly check
      # tied to the wall clock alone would mostly be skipped. RandomizedDelaySec
      # keeps the catch-up run out of the boot storm.
      systemd.timers.restic-check = {
        description = "Weekly restic repository check";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "weekly";
          Persistent = true;
          RandomizedDelaySec = "30m";
        };
      };

      # run a check by hand without sudo: systemctl start restic-check
      host.userManagedUnits = [ "restic-check.service" ];

      # `restic-repo <args>` = restic against this repo, with the password wired
      # in — the interactive counterpart to the units above and in ../mail-backup,
      # and the only sane way to run snapshots/check/restore by hand. Needs root
      # to read the password file and the repo.
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "restic-repo";
          runtimeInputs = [ pkgs.restic ];
          text = ''
            ${env}
            exec restic "$@"
          '';
        })
      ];
    })
  ];
}
