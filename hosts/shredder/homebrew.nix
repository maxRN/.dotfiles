{
  homebrew = {
    enable = true;
    # Open-source tailscaled (system daemon `homebrew.mxcl.tailscale`): unlike
    # the standalone/App Store apps it can be a Tailscale SSH server. Started
    # once by hand with `sudo brew services start tailscale`.
    brews = [ "tailscale" ];
    casks = [
      "docker-desktop"
      "yaak"
      "slack"
    ];
  };
}
