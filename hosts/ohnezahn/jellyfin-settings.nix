# Only declarative, non-secret preferences belong here. Leave the wizard,
# generated paths, plugin credentials, per-user state and caches to Jellyfin.
{ mediaRoot, port }:
let
  strings = values: { string = values; };
  screen = [
    "Embedded Image Extractor"
    "Screen Grabber"
  ];
  video = [
    "TheTVDB"
    "TheMovieDb"
    "The Open Movie Database"
  ];
  tv = [
    "TheTVDB"
    "TVmaze"
    "TheMovieDb"
  ];
  similarVideo = [
    "AniDB"
    "TheMovieDb"
    "Local Genre/Tag"
  ];
  similarMusic = [ "Local Genre/Tag" ];
  albumArt =
    map
      (type: {
        Type = type;
        Limit = if type == "Primary" then 1 else 0;
        MinWidth = if type == "Backdrop" then 1280 else 0;
      })
      [
        "Primary"
        "Art"
        "BoxRear"
        "Banner"
        "Box"
        "Disc"
        "Logo"
        "Menu"
        "Thumb"
        "Backdrop"
      ];
  providers =
    type:
    {
      metadata ? [ ],
      metadataOrder ? metadata,
      images,
      similar ? [ ],
      similarOrder ? similar,
      art ? [ ],
    }:
    {
      Type = type;
      MetadataFetchers = strings metadata;
      MetadataFetcherOrder = strings metadataOrder;
      ImageFetchers = strings images;
      ImageFetcherOrder = strings images;
      SimilarItemProviders = strings similar;
      SimilarItemProviderOrder = strings similarOrder;
      ImageOptions.ImageOption = art;
    };
  musicMetadata = {
    metadata = [ "MusicBrainz" ];
    metadataOrder = [
      "MusicBrainz"
      "TheAudioDB"
    ];
    similar = similarMusic;
  };
  library =
    {
      folder,
      collection,
      types,
      refresh ? 0,
      trickplay ? false,
      subtitles ? [ ],
    }:
    let
      path = "${mediaRoot}/${folder}";
      music = collection == "music";
    in
    {
      inherit folder collection path;
      options = {
        Enabled = true;
        EnableRealtimeMonitor = true;
        EnableLUFSScan = true;
        EnableTrickplayImageExtraction = trickplay;
        ExtractTrickplayImagesDuringLibraryScan = false;
        EnableChapterImageExtraction = false;
        PathInfos.MediaPathInfo = [ { Path = path; } ];
        EnableInternetProviders = true;
        EnableAutomaticSeriesGrouping = false;
        SaveLocalMetadata = false;
        AutomaticRefreshIntervalDays = refresh;
        LocalMetadataReaderOrder = strings [ "Nfo" ];
        SaveSubtitlesWithMedia = music;
        SkipSubtitlesIfAudioTrackMatches = false;
        SkipSubtitlesIfEmbeddedSubtitlesPresent = false;
        RequirePerfectSubtitleMatch = true;
        SubtitleDownloadLanguages = strings subtitles;
        AllowEmbeddedSubtitles = "AllowAll";
        TypeOptions.TypeOptions = types;
      }
      // (
        if music then
          { }
        else
          {
            PreferredMetadataLanguage = "en";
            MetadataCountryCode = "DE";
          }
      );
    };
in
{
  libraries = {
    Movies = library {
      folder = "movies";
      collection = "movies";
      refresh = 60;
      subtitles = [ "eng" ];
      types = [
        (providers "Movie" {
          metadata = [
            "AniList"
            "AniDB"
          ]
          ++ video;
          images = [
            "Fanart"
            "AniDB"
            "AniList"
          ]
          ++ video
          ++ screen;
          similar = similarVideo;
        })
      ];
    };
    Shows = library {
      folder = "shows";
      collection = "tvshows";
      refresh = 30;
      trickplay = true;
      types = [
        (providers "Series" {
          metadata = [
            "AniList"
            "AniDB"
            "Missing Episode Fetcher"
          ]
          ++ tv
          ++ [ "The Open Movie Database" ];
          images = [
            "Fanart"
            "AniDB"
            "AniList"
          ]
          ++ tv;
          similar = similarVideo;
        })
        (providers "Season" {
          metadata = [ "AniDB" ] ++ tv;
          images = [
            "Fanart"
            "AniDB"
            "AniList"
          ]
          ++ tv;
        })
        (providers "Episode" {
          metadata = [
            "AniDB"
            "AniList"
          ]
          ++ tv
          ++ [ "The Open Movie Database" ];
          images = tv ++ [ "The Open Movie Database" ] ++ screen;
        })
      ];
    };
    Music = library {
      folder = "music";
      collection = "music";
      types = [
        (providers "MusicArtist" (
          musicMetadata
          // {
            images = [ "TheAudioDB" ];
            similarOrder = [ "ListenBrainz" ] ++ similarMusic;
          }
        ))
        (providers "MusicAlbum" (
          musicMetadata
          // {
            images = [
              "Cover Art Archive"
              "TheAudioDB"
            ];
            art = albumArt;
          }
        ))
        (providers "Audio" {
          images = [ "Image Extractor" ];
          similar = similarMusic;
        })
        (providers "MusicVideo" { images = screen; })
      ];
    };
  };

  server = {
    system = {
      ServerName = "ohnezahn";
      UICulture = "de";
      PreferredMetadataLanguage = "en";
      MetadataCountryCode = "DE";
      QuickConnectAvailable = true;
      EnableLegacyAuthorization = false;
      RemoteClientBitrateLimit = 0;
      DisplaySpecialsWithinSeasons = true;
      EnableGroupingMoviesIntoCollections = false;
      EnableGroupingShowsIntoCollections = false;
      MinResumePct = 5;
      MaxResumePct = 90;
      MinResumeDurationSeconds = 300;
      LibraryMonitorDelay = 60;
      LibraryUpdateDuration = 30;
      TrickplayOptions = {
        Interval = 10000;
        WidthResolutions.int = [ 320 ];
        TileHeight = 10;
        TileWidth = 10;
        JpegQuality = 90;
        Qscale = 4;
        ProcessThreads = 1;
        ScanBehavior = "NonBlocking";
        EnableHwAcceleration = false;
        EnableHwEncoding = false;
        EnableKeyFrameOnlyExtraction = false;
        ProcessPriority = "BelowNormal";
      };
      PluginRepositories.RepositoryInfo = [
        {
          Name = "Jellyfin Stable";
          Url = "https://repo.jellyfin.org/files/plugin/manifest.json";
          Enabled = true;
        }
        {
          Name = "Last FM";
          Url = "https://raw.githubusercontent.com/danielfariati/jellyfin-plugin-lastfm/refs/heads/master/manifest.json";
          Enabled = true;
        }
      ];
    };
    network = {
      InternalHttpPort = port;
      PublicHttpPort = port;
      EnableIPv4 = true;
      EnableIPv6 = false;
      EnableRemoteAccess = true;
      AutoDiscovery = true;
      LocalNetworkSubnets = strings [
        "10.10.0.0/24"
        "100.64.0.0/10"
        "fd7a:115c:a1e0::/48"
      ];
    };
    encoding = {
      HardwareAccelerationType = "none";
      EncodingThreadCount = -1;
      H264Crf = 23;
      H265Crf = 28;
      EnableThrottling = false;
      AllowHevcEncoding = false;
      AllowAv1Encoding = false;
      EnableSubtitleExtraction = true;
      SubtitleExtractionTimeoutMinutes = 30;
      HardwareDecodingCodecs = strings [
        "h264"
        "vc1"
      ];
    };
  };
  plugins = {
    AniDB = {
      TitlePreference = "Localized";
      TitleSimilarityThreshold = 50;
      ImportGenres = true;
      ImportTags = true;
      ImportCommunityRating = true;
      UseAniDbSeasonNames = true;
      UseAniBridgeMappings = true;
      EnableSimilarItems = true;
      MaxGenres = 5;
      IncludeAdultTags = false;
      MinimumTagWeight = 400;
      RequestIntervalMs = 2500;
    };
    AniList = {
      TitlePreference = "Localized";
      OriginalTitlePreference = "JapaneseRomaji";
      PersonRoleFilterPreference = "Background";
      AddOverview = true;
      MaxGenres = 5;
      AniListShowSpoilerTags = true;
      UseAnitomyLibrary = false;
    };
    MusicBrainz = {
      Server = "https://musicbrainz.org";
      RateLimit = 1;
      ReplaceArtistName = false;
    };
    Tmdb = {
      IncludeAdult = false;
      ImportSeasonName = false;
      MaxCastMembers = 15;
      MaxCrewMembers = 15;
    };
    TMDbBoxSets = {
      MinimumNumberOfMovies = 2;
      StripCollectionKeywords = false;
    };
    Tvdb = {
      OriginalTitle = true;
      IncludeMissingSpecials = true;
      ImportSeasonName = false;
      FallbackToOriginalLanguage = false;
      CacheDurationInDays = 7;
      MetadataUpdateInHours = 2;
    };
  };
}
