# hephaestus: implementer host (common/implementer.nix), Fujitsu Esprimo P957,
# i7-7700, 32 GB.
{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ../common/implementer.nix
  ];

  host = {
    hostName = "hephaestus";
    stateVersion = "26.11";
  };

  implementer = {
    userMemoryHigh = "26G";
    userMemoryMax = "28G";
  };

  # Measurement host [USER 2026-11-26]: vulcanus builds and runs the agents and
  # hands branches over for held timing runs. Its dk key may log in here as dk;
  # nothing logs in from here to vulcanus.
  users.users.dk.openssh.authorizedKeys.keyFiles = [ ../common/keys/id_vulcanus.pub ];
}
