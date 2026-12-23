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
}
