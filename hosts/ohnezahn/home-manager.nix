{
  pkgs,
  pkgs-unstable,
  ...
}:
{
  imports = [
    ../../home/default.nix
    ../../home/darwin.nix
    ./ssh.nix
    ./hledger.nix
    ./media-backup.nix
  ];

  programs.hermes-agent.enable = true;

  home.packages =
    let
      unstable = with pkgs-unstable; [
        astro-language-server
      ];

      stable = with pkgs; [
        nixos-rebuild-ng
      ];
    in
    stable ++ unstable;
}
