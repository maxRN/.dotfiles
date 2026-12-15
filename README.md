# My (new) dotfiles


## MacOS settings

- Disable language switcher pop-up: https://stackoverflow.com/questions/77248249/disable-macos-sonoma-text-insertion-point-cursor-caps-lock-indicator
```shell
sudo mkdir -p /Library/Preferences/FeatureFlags/Domain
sudo /usr/libexec/PlistBuddy -c "Add 'redesigned_text_cursor:Enabled' bool false" /Library/Preferences/FeatureFlags/Domain/UIKit.plist
```

## New device

- set keyboard layout to English - ABC
- generate ssh key
- login to github in browser and add ssh key
- install xcode tools
- install lix
- clone dotfiles
- add new host for new machine
    - find out hostname with 'scutil ...'
    - Or change it beforehand to a cooler name
    - adapt in config
- install nix-darwin: https://github.com/nix-darwin/nix-darwin

```shell
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake .#ohnezahn
```

  Afterwards use `make build`/`make switch` (see the Makefile). On ohnezahn,
  pick the profile explicitly: `make switch PROFILE=ohnezahn-server`.

- install Karabiner-Elements from the website: https://karabiner-elements.pqrs.org/
    - Kanata doesn't use Karabiner's remapping. It needs the Karabiner
      VirtualHIDDevice driver and daemon that Karabiner-Elements installs and runs.
    - Allow the driver in General > Login Items & Extensions
    - Input Monitoring goes to `Kanata.app`, see below

### Enable the Kanata service on macOS

The launchd service runs Kanata through a `Kanata.app` bundle. macOS Tahoe 26
does not reliably add plain command-line executables to Privacy & Security, so
the app bundle gives Input Monitoring a stable, visible entry.

Activation copies the bundle to `/Applications/Kanata.app` and signs it with a
self-signed certificate that it creates on first run in
`/var/lib/kanata-codesign`. The Input Monitoring grant is tied to that
certificate, so it survives Kanata updates. Grant it once per machine. Deleting
`/var/lib/kanata-codesign` creates a new certificate and requires a new grant.

1. Build and activate the host configuration so the app exists:

    ```shell
    sudo darwin-rebuild switch --flake .#shredder
    ```

2. Open **System Settings → Privacy & Security → Input Monitoring**.
3. Click `+`, press `Shift-Command-G` in the file picker, and enter:

    ```text
    /Applications/Kanata.app
    ```

4. Select **Kanata.app** and enable its toggle. Also ensure Kanata is allowed under
   **General → Login Items & Extensions** if macOS lists it there.
5. Stop any Kanata process that was started manually, then restart the service:

    ```shell
    sudo launchctl kickstart -k system/org.nixos.kanata
    ```

6. Verify that launchd reports a running process:

    ```shell
    launchctl print system/org.nixos.kanata | rg 'state = running|pid ='
    ```

If launchd reports `Abort trap: 6` or the macOS logs contain
`TCC deny IOHIDDeviceOpen`, remove Kanata from Input Monitoring, add
`/Applications/Kanata.app` again, and restart the service.


- after setup steps:
- chsh -s to make fish default
- Setup 80% charge limit in settings.
- Optionally install tailscale if needed

## Pi extensions

Home Manager symlinks Pi's keybindings and global extensions from
[`home/dotfiles/pi`](home/dotfiles/pi). The extension files also contain the
Pi event hooks. Pi's settings, credentials, and session data stay local.

If migrating a machine with an existing `~/.pi/agent/extensions` directory,
move it aside before switching so Home Manager can create the symlink:

```sh
backup=$(mktemp -d ~/.pi/agent/extensions-backup.XXXXXX) &&
  mv ~/.pi/agent/extensions "$backup/extensions" &&
  make switch
```

Run `/reload` in Pi to pick up the linked extensions.

## Config reference

- Kanata: https://jtroo.github.io/config.html#tap-hold
- Someone else's Kanata config: https://github.com/linkarzu/dotfiles-latest/blob/main/kanata/configs/macos.kbd
