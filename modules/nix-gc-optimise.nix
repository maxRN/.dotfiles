{
  pkgs,
  ...
}:
{
  # Stable's default Lix is still 2.94; 2.95 from 26.05 is cached and passes on darwin.
  nix.package = pkgs.lixPackageSets.lix_2_95.lix;

  nix.optimise.automatic = true;

  # Keep recent store paths so automatic GC does not force re-downloads.
  nix.gc = {
    automatic = true;
    options = "--delete-older-than 30d";
  };

  # System-wide binary caches (applies to every nix / darwin-rebuild / nix develop).
  # cache.nixos.org is already the default; these append via extra-*.
  nix.settings = {
    extra-substituters = [
      "https://nix-community.cachix.org"
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];

    # Parallel substitution helps when pulling many small NARs.
    max-substitution-jobs = 16;
    http-connections = 64;
  };
}
