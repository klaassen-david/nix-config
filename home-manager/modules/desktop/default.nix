{ pkgs, ... }:

{
  imports = [
    ../sway
    ../browser
    ../zathura
    ../kdeconnect
    ../nextcloud-sync
    ../calendar
    ../theme
    ../agora # active with host.capabilities.agora
  ];

  home.packages = with pkgs; [
    # fonts
    nerd-fonts.fira-code
    corefonts
    freetype

    pulseaudio

    # gaming
    steamcmd
    steam-run
    adwaita-icon-theme
    wineWow64Packages.stable
    winetricks
    vulkan-tools
    mangohud
    heroic

    # password manager
    proton-pass
  ];

  fonts.fontconfig.enable = true;

  # Middle-click paste of the primary selection. gsettings-desktop-schemas ships
  # this key defaulting to false, and ghostty honours it since 1.3.0, so without
  # this every GTK app (ghostty included) ignores the middle button.
  dconf.settings."org/gnome/desktop/interface".gtk-enable-primary-paste = true;

  # nvim's own .desktop entry is Terminal=true, which xdg-open can't launch
  # from a graphical context — wrap it in a ghostty invocation instead.
  xdg.desktopEntries.nvim-ghostty = {
    name = "Neovim (ghostty)";
    genericName = "Text Editor";
    exec = "ghostty-window nvim %F";
    terminal = false;
    icon = "nvim";
    categories = [ "Utility" "TextEditor" ];
    mimeType = [
      "text/plain"
      "text/markdown"
      "application/json"
      "text/x-shellscript"
      "text/x-nix"
    ];
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # editor (terminal nvim via the ghostty wrapper entry above)
      "text/plain" = "nvim-ghostty.desktop";
      "text/markdown" = "nvim-ghostty.desktop";
      "application/json" = "nvim-ghostty.desktop";
      "text/x-shellscript" = "nvim-ghostty.desktop";
      "text/x-nix" = "nvim-ghostty.desktop";

      # mail
      "x-scheme-handler/mailto" = "thunderbird.desktop";
      "message/rfc822" = "thunderbird.desktop";

      # LibreOffice Writer (doc/docx/odt)
      "application/msword" = "writer.desktop";
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = "writer.desktop";
      "application/vnd.oasis.opendocument.text" = "writer.desktop";

      # LibreOffice Calc (xls/xlsx/ods/csv)
      "application/vnd.ms-excel" = "calc.desktop";
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" = "calc.desktop";
      "application/vnd.oasis.opendocument.spreadsheet" = "calc.desktop";
      "text/csv" = "calc.desktop";

      # LibreOffice Impress (ppt/pptx/odp)
      "application/vnd.ms-powerpoint" = "impress.desktop";
      "application/vnd.openxmlformats-officedocument.presentationml.presentation" = "impress.desktop";
      "application/vnd.oasis.opendocument.presentation" = "impress.desktop";
    };
  };

  # Home Manager
  services.udiskie = {
    enable = true;
    automount = true;
    notify = true;
    tray = "auto"; # FIXME does not show
  };
}
