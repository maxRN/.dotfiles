# Local packages, used by the flake's `packages` output and by home-manager.
{ pkgs }:
{
  grafana-check = pkgs.callPackage ../hosts/ohnezahn/grafana/check.nix { };
  paper-mono = pkgs.callPackage ./paper-mono { };
  paper-mono-slashed-zero = pkgs.callPackage ./paper-mono { slashedZero = true; };
}
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
  aerospace = pkgs.callPackage ./aerospace { };
  secretive = pkgs.callPackage ./secretive { };
}
// pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "aarch64-darwin") {
  switchblade = pkgs.callPackage ./switchblade { };
}
