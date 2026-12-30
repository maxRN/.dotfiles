{ config, ... }:
let
  piDir = config.lib.file.mkOutOfStoreSymlink "${config.dotfiles.path}/home/dotfiles/pi";
in
{
  home.file = {
    ".pi/agent/keybindings.json".source = piDir + "/keybindings.json";
    ".pi/agent/extensions".source = piDir + "/extensions";
  };

  # Forward Pi selections to the Rex client's clipboard.
  programs.fish.shellInit = ''
    if test -n "$REX_BLOCK"
      set -gx PI_CLIPBOARD_OSC52 1
    end
  '';
}
