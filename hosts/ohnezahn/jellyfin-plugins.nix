{ pkgs }:
let
  release = version: url: hash: {
    inherit version;
    src = pkgs.fetchzip {
      inherit url hash;
      stripRoot = false;
    };
  };
  stable =
    slug: version:
    release version "https://repo.jellyfin.org/files/plugin/${slug}/${slug}_${version}.zip";
in
{
  "AniDB" = stable "anidb" "13.0.0.0" "sha256-TiMl1kloW43CpKrLGaU9uZxrHi/oZHTA8Eu7MsRDneM=";
  "AniList" = stable "anilist" "15.0.0.0" "sha256-UDLeIn1I4JqEyIhN5ECd9uJCWgL6RtzFDhuwgzdk4Jc=";
  "Cover Art Archive" =
    stable "cover-art-archive" "10.0.0.0"
      "sha256-XMGoP6v7sjT9OknU/3qlNYDvmK1DAHzYEOtqbcAdTUQ=";
  "Fanart" = stable "fanart" "15.0.0.0" "sha256-aKCH+H4sJIewkLCXoqM5R+QadpgiYjvVa70Gnu6Hy6Q=";
  "Playback Reporting" =
    stable "playback-reporting" "19.0.0.0"
      "sha256-L8/faWR2Yaa0yNL9W3u9BPDk7mEoSlsLeB2wyvdGNOk=";
  "Reports" = stable "reports" "20.0.0.0" "sha256-gDN55/QIvez8SN5vRCGcfx5C9r3+BJXxkVvdGG6Ouf8=";
  "TMDb Box Sets" =
    stable "tmdb-box-sets" "15.0.0.0"
      "sha256-hCUSAMaDW04oloCtgHBysacWY0OXyN0+ItYnDl4zbcE=";
  "TVmaze" = stable "tvmaze" "14.0.0.0" "sha256-vKtXi72dHFKSZ0zATskcAbzftuSWZ6NK04HzBqIL7eg=";
  "TheTVDB" = stable "thetvdb" "24.0.0.0" "sha256-nSidMGw+gkILzPVBvgiIYraC+9QuRj70epr5jKstybY=";
  "Open Subtitles" =
    stable "open-subtitles" "25.0.0.0"
      "sha256-If7p65jk2tbRJsKBSKJFrnW8/++MaDcRK0azfc8gco0=";
  "SSO-OIDC-Authentication" =
    release "2.2.0.0"
      "https://github.com/aussierk/jellyfin-plugin-oidc/releases/download/v2.2.0.0/oidc-rbac.zip"
      "sha256-739zxGEodPvBW97PG4qLwiDYHY9zpuL5vDsEWVa55m8=";

  # The upstream Last.fm zip ships without meta.json. Supply the catalog
  # identity on clean installs, retaining local artwork on existing ones.
  "Last.fm" =
    let
      version = "10.11.0.16";
    in
    release version
      "https://github.com/danielfariati/jellyfin-plugin-lastfm/releases/download/${version}/lastfm_${version}.zip"
      "sha256-thnPV8pZkmVmXrMH1ngmKQk26I5o8a85UL7Kk0rcboc="
    // {
      meta = pkgs.writeText "lastfm-meta.json" (
        builtins.toJSON {
          inherit version;
          name = "Last.fm";
          guid = "5e7fe7f0-b048-429e-a431-b1a7e69c930d";
          owner = "danielfariati";
          category = "music";
          targetAbi = "10.11.9.0";
        }
      );
    };
}
