# Jellyfin media server. nix-darwin has no services.jellyfin, so this is a
# plain launchd daemon running nixpkgs' jellyfin (wrapped with jellyfin-ffmpeg)
# as the primary user. A system daemon (not a user agent) so it also comes back
# after `fdesetup authrestart`, which stops at the login window.
#
# State (config, metadata DB, users) lives in the home directory; the media
# itself lives on the external exFAT HDD mounted at /Volumes/storage. Libraries
# are set up once in the web UI (http://ohnezahn:8096) and point at
# ${mediaRoot}/{movies,shows,music}.
#
# TCC: reading a removable volume needs a grant, and a daemon can't show the
# consent prompt, so its opendir() on /Volumes/storage just blocks (the web UI's
# folder picker loads forever). The daemon therefore starts through a tiny
# launcher app that spawns (not execs) Jellyfin: the launcher stays the
# responsible process, so TCC checks *its* identity. Activation signs it with a
# per-machine certificate (../../modules/sign-app.sh), so the grant survives
# updates. Grant once: System Settings › Privacy & Security › Full Disk Access ›
# + › ${launcherAppPath}, then
# `sudo launchctl kickstart -k system/org.nixos.jellyfin`.
{
  config,
  lib,
  pkgs,
  pkgs-unstable,
  ...
}:
let
  # Stable nixpkgs lags a major version behind (10.11 vs 12.x upstream).
  #
  # Without OpenColorIO (upstream's jellyfin-ffmpeg builds don't use it either):
  # ocio_wrapper.cpp is ffmpeg's only C++ file, and on case-insensitive APFS its
  # libc++ `#include <version>` picks up jellyfin-ffmpeg's top-level VERSION
  # file ("8.1.3") instead, so the build fails. That's also why
  # cache.nixos.org has no aarch64-darwin build of 12.x.
  jellyfin = pkgs-unstable.jellyfin.override {
    jellyfin-ffmpeg = pkgs-unstable.jellyfin-ffmpeg.override {
      ffmpeg_8-full = pkgs-unstable.ffmpeg_8-full.override { withOpenColorIO = false; };
    };
  };
  user = config.system.primaryUser;
  home = config.users.users.${user}.home;
  volume = "/Volumes/storage";
  mediaRoot = "${volume}/media";
  stateDir = "${home}/Library/Application Support/jellyfin";
  cacheDir = "${home}/Library/Caches/jellyfin";
  logDir = "${home}/Library/Logs/jellyfin";

  identifier = "org.nixos.jellyfin";
  launcherAppPath = "/Applications/Jellyfin Server.app";

  # Runs argv[1..] as a child, forwards termination signals, exits with its
  # status. Takes the program as an argument so the binary (and with it the
  # signature TCC pins) doesn't change when Jellyfin is updated.
  launcherSource = pkgs.writeText "jellyfin-launcher.c" ''
    #include <errno.h>
    #include <signal.h>
    #include <spawn.h>
    #include <stdio.h>
    #include <sys/wait.h>

    extern char **environ;
    static pid_t child = -1;

    static void forward(int sig) {
      if (child > 0) kill(child, sig);
    }

    int main(int argc, char **argv) {
      if (argc < 2) {
        fprintf(stderr, "usage: %s <program> [args...]\n", argv[0]);
        return 64;
      }
      signal(SIGTERM, forward);
      signal(SIGINT, forward);
      signal(SIGHUP, forward);
      int err = posix_spawn(&child, argv[1], NULL, NULL, argv + 1, environ);
      if (err != 0) {
        errno = err;
        perror(argv[1]);
        return 127;
      }
      int status;
      while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR) {
          perror("waitpid");
          return 1;
        }
      }
      return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    }
  '';

  launcherInfo = (pkgs.formats.plist { }).generate "Info.plist" {
    CFBundleDevelopmentRegion = "English";
    CFBundleExecutable = "jellyfin-launcher";
    CFBundleIdentifier = identifier;
    CFBundleInfoDictionaryVersion = "6.0";
    CFBundleName = "Jellyfin Server";
    CFBundlePackageType = "APPL";
    CFBundleShortVersionString = "1";
    CFBundleVersion = "1";
    LSBackgroundOnly = true;
  };

  launcherApp = pkgs.runCommandCC "jellyfin-launcher-app" { } ''
    app="$out/Applications/Jellyfin Server.app/Contents"
    mkdir -p "$app/MacOS"
    cp ${launcherInfo} "$app/Info.plist"
    $CC -O2 -Wall -Werror -o "$app/MacOS/jellyfin-launcher" ${launcherSource}
    printf 'APPL????' > "$app/PkgInfo"
  '';

  signApp = pkgs.writeShellApplication {
    name = "sign-app";
    runtimeInputs = [ pkgs.openssl ];
    text = builtins.readFile ../../modules/sign-app.sh;
  };

  # Reuse the enrolled userspace node, never the host's default socket. As in
  # modules/server.nix, use Homebrew's version to match the on-disk state.
  tsDir = "${home}/jellyfin-tailscale";
  tsStart = pkgs.writeShellScript "jellyfin-tailscale" ''
    set -eu
    umask 077
    mkdir -p '${tsDir}'
    socket='${tsDir}/tailscaled.sock'
    ts() { /opt/homebrew/bin/tailscale --socket="$socket" "$@"; }
    # On first enrollment, approve the URL in ~/Library/Logs/jellyfin-tailscale.log.
    (
      until [ -S "$socket" ] && ts up --hostname=jellyfin --accept-dns=false --accept-routes=false; do
        sleep 5
      done
      until ts serve --bg --https=443 http://127.0.0.1:8096; do sleep 5; done
    ) &
    exec /opt/homebrew/bin/tailscaled --tun=userspace-networking \
      --statedir='${tsDir}' --socket="$socket" --port=0
  '';

  issuer = "https://auth.maxrn.dev";
  oidcSecret = config.sops.secrets."jellyfin_oidc/ClientSecret".path;
  oidcConfig = config.sops.templates."jellyfin-oidc.xml".path;

  # Pin releases whose targetAbi matches Jellyfin. Official catalog:
  # https://repo.jellyfin.org/files/plugin/manifest.json
  # Jellyfin rewrites meta.json at runtime, so each plugin is copied into
  # plugins/<name>_<version> rather than symlinked. Only OIDC settings are
  # managed below; OpenSubtitles credentials stay in the web UI.
  plugins = {
    # Fork: maxRN/jellyfin-plugin-oidc. Use the unmodified upstream 12.4 build.
    "SSO-OIDC-Authentication" = {
      version = "2.2.0.0";
      src = pkgs.fetchzip {
        url = "https://github.com/aussierk/jellyfin-plugin-oidc/releases/download/v2.2.0.0/oidc-rbac.zip";
        hash = "sha256-739zxGEodPvBW97PG4qLwiDYHY9zpuL5vDsEWVa55m8=";
        stripRoot = false;
      };
    };
    "Open Subtitles" = {
      version = "25.0.0.0";
      src = pkgs.fetchzip {
        url = "https://repo.jellyfin.org/files/plugin/open-subtitles/open-subtitles_25.0.0.0.zip";
        hash = "sha256-If7p65jk2tbRJsKBSKJFrnW8/++MaDcRK0azfc8gco0=";
        stripRoot = false;
      };
    };
  };

  # Installs each plugin unless that exact store path is already in place,
  # removes other versions of it (catalog updates, old pins), and turns off
  # Jellyfin's own auto-update for it so nix stays the source of truth.
  # Plugins installed through the web UI are left alone.
  installPlugins = lib.concatStrings (
    lib.mapAttrsToList (name: p: ''
      dest="$plugins/${name}_${p.version}"
      if [ "$(cat "$dest/.nix-source" 2>/dev/null)" != "${p.src}" ]; then
        rm -rf "$dest"
        cp -R "${p.src}" "$dest"
        chmod -R u+w "$dest"
        ${lib.getExe pkgs.jq} '.autoUpdate = false' "${p.src}/meta.json" > "$dest/meta.json"
        echo "${p.src}" > "$dest/.nix-source"
        echo "jellyfin-start: installed plugin ${name} ${p.version}"
      fi
      for old in "$plugins/${name}"_*; do
        [ "$old" = "$dest" ] || [ ! -d "$old" ] || { rm -rf "$old"; echo "jellyfin-start: removed $old"; }
      done
    '') plugins
  );

  start = pkgs.writeShellScript "jellyfin-start" ''
    # Blocks until the HDD is mounted (also when it's unplugged at boot).
    /bin/wait4path ${volume}
    mkdir -p ${mediaRoot}/movies ${mediaRoot}/shows ${mediaRoot}/music \
      "${stateDir}/config" "${stateDir}/plugins" "${cacheDir}" "${logDir}"
    plugins="${stateDir}/plugins"
    # sops-install-secrets runs independently at boot. Copy, don't symlink:
    # the plugin rewrites its XML. Account bindings live in a separate JSON file.
    until [ -s '${oidcConfig}' ] && [ -s '${oidcSecret}' ]; do sleep 2; done
    mkdir -p "$plugins/configurations"
    /usr/bin/install -m 600 '${oidcConfig}' "$plugins/configurations/Jellyfin.Plugin.OIDC.xml" || exit 1
    ${installPlugins}
    exec ${jellyfin}/bin/jellyfin \
      --datadir "${stateDir}" \
      --configdir "${stateDir}/config" \
      --cachedir "${cacheDir}" \
      --logdir "${logDir}"
  '';
in
{
  system.activationScripts.extraActivation.text = lib.mkAfter ''
    ${lib.getExe signApp} "${launcherApp}/Applications/Jellyfin Server.app" ${lib.escapeShellArg launcherAppPath} /var/lib/jellyfin-codesign ${identifier} jellyfin-codesign
  '';

  # Same label and path as the original user LaunchAgent, so switch adopts it.
  launchd.user.agents.jellyfin-tailscale.serviceConfig = {
    Label = "dev.maxrn.jellyfin-tailscale";
    ProgramArguments = [ "${tsStart}" ];
    KeepAlive = true;
    ThrottleInterval = 10;
    StandardErrorPath = "${home}/Library/Logs/jellyfin-tailscale.log";
  };

  sops.secrets."jellyfin_oidc/ClientId".owner = user;
  sops.secrets."jellyfin_oidc/ClientSecret".owner = user;
  sops.templates."jellyfin-oidc.xml" = {
    owner = user;
    content = ''
      <PluginConfiguration>
        <Providers>
          <OidcProviderConfig>
            <ProviderId>pocketid</ProviderId>
            <DisplayName>Pocket ID</DisplayName>
            <Authority>${issuer}</Authority>
            <ClientId>${config.sops.placeholder."jellyfin_oidc/ClientId"}</ClientId>
            <ClientSecretFile>${oidcSecret}</ClientSecretFile>
            <Scopes>openid profile email groups</Scopes>
            <RoleClaim>groups</RoleClaim>
            <UsernameClaim>preferred_username</UsernameClaim>
            <DisplayNameClaim>name</DisplayNameClaim>
            <EmailClaim>email</EmailClaim>
            <EmailVerifiedClaim>email_verified</EmailVerifiedClaim>
            <SyncDisplayName>false</SyncDisplayName>
            <PictureClaim>picture</PictureClaim>
            <SyncProfileImage>true</SyncProfileImage>
            <Enabled>true</Enabled>
            <ButtonColor>#4285f4</ButtonColor>
            <StrictAccessTokenValidation>true</StrictAccessTokenValidation>
            <AllowLoopbackAuthority>false</AllowLoopbackAuthority>
            <AllowLinkLocalAuthority>false</AllowLinkLocalAuthority>
            <TrustedForEmailLinking>false</TrustedForEmailLinking>
            <PinnedAuthority>${issuer}</PinnedAuthority>
            <PinnedIssuer>${issuer}</PinnedIssuer>
            <PinnedTokenEndpoint>${issuer}/api/oidc/token</PinnedTokenEndpoint>
            <PinnedJwksUri>${issuer}/.well-known/jwks.json</PinnedJwksUri>
            <PinnedUserInfoEndpoint>${issuer}/api/oidc/userinfo</PinnedUserInfoEndpoint>
            <PinnedAuthorizeEndpoint>${issuer}/authorize</PinnedAuthorizeEndpoint>
          </OidcProviderConfig>
        </Providers>
        <RoleMappings>
          <RoleMapping>
            <RoleName>jellyfin</RoleName>
            <ProviderFilter>pocketid</ProviderFilter>
            <IsAdmin>false</IsAdmin>
            <EnableAllLibraries>true</EnableAllLibraries>
            <EnableMediaPlayback>true</EnableMediaPlayback>
            <EnableRemoteAccess>true</EnableRemoteAccess>
            <EnableTranscodeAudio>true</EnableTranscodeAudio>
            <EnableTranscodeVideo>true</EnableTranscodeVideo>
            <EnableContentDeletion>false</EnableContentDeletion>
          </RoleMapping>
        </RoleMappings>
        <AutoCreateUsers>false</AutoCreateUsers>
        <MigrateLocalUsers>false</MigrateLocalUsers>
        <RequireVerifiedEmail>false</RequireVerifiedEmail>
        <LinkExistingUsersByEmail>false</LinkExistingUsersByEmail>
        <ManageUserPolicy>false</ManageUserPolicy>
        <ManageLoginButtonBranding>true</ManageLoginButtonBranding>
        <HideManualLogin>false</HideManualLogin>
        <LoginTitle>Please sign in</LoginTitle>
        <ServerBaseUrl>https://jellyfin.diplodocus-barley.ts.net</ServerBaseUrl>
      </PluginConfiguration>
    '';
  };

  launchd.daemons.jellyfin.serviceConfig = {
    ProgramArguments = [
      "${launcherAppPath}/Contents/MacOS/jellyfin-launcher"
      "${start}"
    ];
    UserName = user;
    GroupName = "staff";
    EnvironmentVariables.HOME = home;
    RunAtLoad = true;
    KeepAlive = true;
    ThrottleInterval = 30;
    # Jellyfin opens one fd per watched file/library item; launchd's default is 256.
    SoftResourceLimits.NumberOfFiles = 65536;
    # launchd opens these before the script runs, so not inside logDir.
    StandardOutPath = "${home}/Library/Logs/jellyfin-launchd.log";
    StandardErrorPath = "${home}/Library/Logs/jellyfin-launchd.log";
  };
}
