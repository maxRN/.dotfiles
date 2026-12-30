# Public desired settings for the remote services, kept outside darwin-rebuild.
# Render with: nix eval --json --file hosts/ohnezahn/pocket-id.nix
# Resolve group names to Pocket ID group IDs when applying. Do not send this
# whole object to either service. See docs/pocket-id.md for the individual parts.
let
  issuer = "https://auth.maxrn.dev";
  claim = "abs_permissions";
  field = claimName: sourceValue: scope: {
    inherit claimName sourceValue;
    sourceType = "user_field";
    scope = [ scope ];
    accessToken = false;
    idToken = true;
    userInfo = true;
  };
in
{
  pocketId = {
    # Optional lets existing clients keep working. ABS verifies the claim.
    applicationConfiguration = {
      emailVerification = "optional";
      emailsVerified = false;
      allowUserSignups = "disabled";
    };
    defaultGroups = [
      "Audiobookshelf User"
      "Jellyfin"
      "paperless"
    ];
    # Only the ABS client receives this policy. No changes to the default
    # mapping or to existing client secrets, callback URLs and access lists.
    customScope = {
      key = claim;
      name = "Audiobookshelf";
      description = "Zugriff auf alle Hörbuch- und Podcastbibliotheken";
    };
    claimMappingPolicy = {
      name = "Audiobookshelf";
      isDefault = false;
      claimMappings = [
        (field "email" "email" "email")
        (field "email_verified" "email_verified" "email")
        (field "preferred_username" "username" "profile")
        (field "name" "full_name" "profile")
        {
          claimName = claim;
          sourceType = "static";
          sourceValue = builtins.toJSON {
            canAccessAllLibraries = true;
            canAccessAllTags = true;
          };
          # Blood requests the claim name as a scope. Include it for openid
          # as well so a missing optional grant cannot block existing users.
          scope = [
            "openid"
            claim
          ];
          accessToken = false;
          idToken = true;
          userInfo = true;
        }
      ];
    };
  };
  audiobookshelf = {
    # Merge with the current version from GET /api/auth-settings/openid.
    openid = {
      inherit issuer;
      publicUrl = "https://abs.maxrn.dev/audiobookshelf";
      scope = "openid profile email";
      groupClaim = "";
      advancedClaim = claim;
      matchUsername = false;
    };
    policy = {
      register = true;
      linkEmail = true;
      sync = false;
    };
  };
}
