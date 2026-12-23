# vulcanus: implementer host (common/implementer.nix), i7-10700, 64 GB.
{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ../common/implementer.nix
  ];

  host = {
    hostName = "vulcanus";
    stateVersion = "26.11";
  };

  implementer = {
    userMemoryHigh = "56G";
    userMemoryMax = "60G";
  };

  # Build and counter host [USER 2026-11-26]: timing runs stay on hephaestus, so
  # this host runs at full frequency. The firmware caps sustained power at 65 W
  # (measured: 134 W hits the 90 C throttle point within 30 s with this cooler).
  powerManagement.cpuFreqGovernor = "performance";
}
