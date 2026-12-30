{
  lib,
  pkgs,
  pkgs-unstable,
  ...
}:
let
  hostname = "shredder";
  localPkgs = import ../../pkgs { inherit pkgs; };
in
{
  imports = [
    ../../modules/darwin-common.nix
    ./homebrew.nix
  ];

  environment.systemPackages = [ localPkgs.switchblade ];
  launchd.user.agents.switchblade.serviceConfig = {
    ProgramArguments = [
      (lib.getExe localPkgs.switchblade)
      "--background"
      "--hotkey"
      "cmd+space"
    ];
    RunAtLoad = true;
  };

  system.defaults.CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys = {
    "64".enabled = false;
    "65".enabled = false;
  };

  system.activationScripts.postActivation.text = ''
    /usr/bin/mdutil -d / /System/Volumes/Data /System/Volumes/Preboot
  '';

  launchd.user.agents.turn-night-shift-on = {
    serviceConfig = {
      Label = "org.nixos.turn-night-shift-on";
      ProgramArguments = [
        "/usr/bin/shortcuts"
        "run"
        "Turn Night Shift On"
      ];
      StartCalendarInterval = {
        Hour = 6;
        Minute = 0;
      };
    };
  };

  networking = {
    hostName = hostname;
    computerName = hostname;
  };

  # Add ability to used TouchID for sudo authentication
  security.pam.services.sudo_local = {
    touchIdAuth = true;
  };

  # The 1Password app only integrates with an op installed at /usr/local/bin/op.
  programs._1password = {
    enable = true;
    package = pkgs-unstable._1password-cli;
  };

}
