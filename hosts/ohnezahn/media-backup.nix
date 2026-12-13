{
  config,
  osConfig,
  pkgs,
  ...
}:
let
  endHour = 6; # Local time, starting at midnight.
  python = pkgs.python3.withPackages (ps: [ ps.pyobjc-framework-Cocoa ]);
  log = "${config.home.homeDirectory}/Library/Logs/media-backup.log";
in
{
  # iCloud Drive needs the logged-in user's session, not a system daemon.
  launchd.agents.media-backup = {
    enable = osConfig.server.enable;
    config = {
      ProgramArguments = [
        "${python}/bin/python3"
        "-u"
        "${./media-backup.py}"
        (toString endHour)
      ];
      # Daytime activation checks permissions without queuing any uploads.
      RunAtLoad = true;
      StartCalendarInterval = builtins.genList (hour: {
        Hour = hour;
        Minute = 0;
      }) endHour;
      ProcessType = "Background";
      StandardOutPath = log;
      StandardErrorPath = log;
    };
  };
}
