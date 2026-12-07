{
  config,
  pkgs,
  lib,
  ...
}:

let
  # Init scripts generated at build time. home-manager's `<tool> init fish |
  # source` starts processes (starship two, plus a psub temp file) in every
  # shell: 12 ms against 4.8 ms for sourcing files (decisions/fish-startup.md).
  initFile = name: cmd: pkgs.runCommand "${name}-init.fish" { } "${cmd} > $out";
  exe = name: lib.getExe config.programs.${name}.package;
in
{
  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set fish_greeting # disable greeting
      fish_vi_key_bindings

      source ${initFile "zoxide" "${exe "zoxide"} init fish"}
      if test "$TERM" != dumb -a "$TERM" != linux
        source ${initFile "starship" "${exe "starship"} init fish --print-full-init"}
      end
      source ${initFile "nix-your-shell" "${exe "nix-your-shell"} fish"}
    '';
    plugins = [
      {
        name = "autopair";
        src = pkgs.fishPlugins.autopair;
      }
      {
        name = "fzf-fish";
        src = pkgs.fishPlugins.fzf-fish;
      }
    ];

    shellAliases."ostt-claude" = "/home/dk/code/ostt3/tools/ostt-claude";

    functions = {
      nvims = {
        body = "nvim -S $argv";
      };

      nd = {
        body = "nix develop $argv";
      };
      ns = {
        body = "nix-shell $argv";
      };

      ls = {
        body = "eza $argv";
      };
      l = {
        body = "eza -l $argv";
      };
      la = {
        body = "eza -laa $argv";
      };
      ll = {
        body = "eza -l $argv";
      };

      cat = {
        body = "bat $argv";
      };

      mkcd = {
        body = "mkdir -p $argv && cd $argv[-1]";
      };

      # Attach to the Setrapla supervisor (Claude session in tmux "sup" on vulcanus).
      osttsup = {
        description = "Attach to the Setrapla supervisor on vulcanus (tmux session sup)";
        body = ''
          echo "Setrapla supervisor on vulcanus. Detach with Ctrl-b, then d (it keeps running)."
          echo "Scroll back: Ctrl-b, then [ (leave with q)."
          ssh -t -i ~/.ssh/id_priv -o IdentitiesOnly=yes dk@10.100.1.5 \
            'tmux attach -t sup \; display-message -d 8000 "Detach: Ctrl-b, then d. Scroll: Ctrl-b, then [ (q leaves)."'
        '';
      };
    };
  };

  home.packages = with pkgs; [
    bat
    eza
    dust
  ];

  programs.starship = {
    enable = true;
    enableFishIntegration = false; # sourced from a generated file, see the let
  };

  programs.zoxide = {
    enable = true;
    enableFishIntegration = false; # sourced from a generated file, see the let
  };

  programs.fzf = {
    enable = true;
    enableFishIntegration = true;
  };

  # Re-exec into fish inside nix-shell / nix shell / nix develop (which all
  # otherwise drop you into bash). Runs after the env is set up, so PATH and
  # dev tools are intact. Unlike any-nix-shell, this also covers `nix develop`.
  programs.nix-your-shell = {
    enable = true;
    enableFishIntegration = false; # sourced from a generated file, see the let
  };
}
