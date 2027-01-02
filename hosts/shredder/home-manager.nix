{
  config,
  lib,
  pkgs,
  pkgs-unstable,
  llmAgents,
  ...
}:
{
  imports = [
    ../../home/default.nix
    ../../home/darwin.nix
  ];

  home.file.".local/libexec/rex".source = pkgs.linkFarm "rex-tools" {
    acli = lib.getExe pkgs-unstable.acli;
    codex = lib.getExe llmAgents.codex;
    direnv = lib.getExe config.programs.direnv.package;
    gh = lib.getExe pkgs.gh;
  };

  home.sessionVariables = {
    ANDROID_HOME = "$HOME/Library/Android/sdk";
  };

  home.sessionPath = [
    "$ANDROID_HOME/platform-tools"
  ];

  # The 1Password app lives in /Applications and updates itself; op comes from
  # programs._1password in ./default.nix.
  home.packages = with pkgs; [
    awscli2
    jdk17
    mysql84
    postgresql
    grafana-loki
  ];
}
