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

  # Plugins from the official repo (https://repo.jellyfin.org/files/plugin/manifest.json;
  # pick the version whose targetAbi matches the server's major version).
  # Jellyfin rewrites meta.json at runtime, so each plugin is copied into
  # plugins/<name>_<version> rather than symlinked. Their settings (e.g.
  # OpenSubtitles credentials) stay in the web UI, under plugins/configurations.
  plugins = {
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
