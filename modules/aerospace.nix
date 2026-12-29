{ pkgs, ... }:
let
  localPkgs = import ../pkgs { inherit pkgs; };
in
{
  services.aerospace.enable = true;
  services.aerospace.package = localPkgs.aerospace;
  services.aerospace.settings = {
    config-version = 2;
    persistent-workspaces = map toString (pkgs.lib.range 1 14);
    accordion-padding = 30;
    after-login-command = [ ];
    after-startup-command = [
      "exec-and-forget borders active_color=0xffe1e3e4 inactive_color=0xff494d64 width=5.0"
    ];
    default-root-container-layout = "tiles";
    default-root-container-orientation = "auto";
    enable-normalization-flatten-containers = true;
    enable-normalization-opposite-orientation-for-nested-containers = true;
    exec-on-workspace-change = [ ];
    gaps.inner = {
      horizontal = 16;
      vertical = 16;
    };
    gaps.outer = {
      bottom = 16;
      left = 16;
      right = 16;
      top = 16;
    };
    key-mapping = {
      preset = "qwerty";
    };
    mode.main.binding = {
      alt-0 = "workspace 10";
      alt-1 = "workspace 1";
      alt-2 = "workspace 2";
      alt-3 = "workspace 3";
      alt-4 = "workspace 4";
      alt-5 = "workspace 5";
      alt-6 = "workspace 6";
      alt-7 = "workspace 7";
      alt-8 = "workspace 8";
      alt-9 = "workspace 9";
      alt-z = "workspace 11";
      alt-x = "workspace 12";
      alt-c = "workspace 13";
      alt-v = "workspace 14";
      alt-comma = "layout accordion horizontal vertical";
      alt-h = "focus left";
      alt-j = "focus down";
      alt-k = "focus up";
      alt-l = "focus right";
      alt-shift-0 = [
        "move-node-to-workspace 10"
        "workspace 10"
      ];
      alt-shift-1 = [
        "move-node-to-workspace 1"
        "workspace 1"
      ];
      alt-shift-2 = [
        "move-node-to-workspace 2"
        "workspace 2"
      ];
      alt-shift-3 = [
        "move-node-to-workspace 3"
        "workspace 3"
      ];
      alt-shift-4 = [
        "move-node-to-workspace 4"
        "workspace 4"
      ];
      alt-shift-5 = [
        "move-node-to-workspace 5"
        "workspace 5"
      ];
      alt-shift-6 = [
        "move-node-to-workspace 6"
        "workspace 6"
      ];
      alt-shift-7 = [
        "move-node-to-workspace 7"
        "workspace 7"
      ];
      alt-shift-8 = [
        "move-node-to-workspace 8"
        "workspace 8"
      ];
      alt-shift-9 = [
        "move-node-to-workspace 9"
        "workspace 9"
      ];
      alt-shift-z = [
        "move-node-to-workspace 11"
        "workspace 11"
      ];
      alt-shift-x = [
        "move-node-to-workspace 12"
        "workspace 12"
      ];
      alt-shift-c = [
        "move-node-to-workspace 13"
        "workspace 13"
      ];
      alt-shift-v = [
        "move-node-to-workspace 14"
        "workspace 14"
      ];
      alt-shift-equal = "resize smart +50";
      alt-shift-h = "move left";
      alt-shift-j = "move down";
      alt-shift-k = "move up";
      alt-shift-l = "move right";
      alt-shift-minus = "resize smart -50";
      alt-shift-semicolon = "mode service";
      alt-shift-tab = "move-workspace-to-monitor --wrap-around next";
      alt-slash = "layout tiles horizontal vertical";
      alt-tab = "workspace-back-and-forth";
    };
    mode.resize.binding = {
      j = [ "resize smart +50" ];
      k = [ "resize smart -50" ];
      h = [ "resize smart-opposite +50" ];
      l = [ "resize smart-opposite -50" ];
      esc = [ "mode main" ];
    };
    mode.service.binding = {
      b = [
        "balance-sizes"
        "mode main"
      ];
      backspace = [
        "close-all-windows-but-current"
        "mode main"
      ];
      r = [ "mode resize" ];
      shift-h = [
        "join-with left"
        "mode main"
      ];
      shift-l = [
        "join-with right"
        "mode main"
      ];
      shift-j = [
        "join-with down"
        "mode main"
      ];
      shift-k = [
        "join-with up"
        "mode main"
      ];
      esc = [
        "reload-config"
        "mode main"
      ];
      f = [
        "layout floating tiling"
        "mode main"
      ];
      x = [
        "fullscreen"
        "mode main"
      ];
    };
    on-focus-changed = [ ];
    on-focused-monitor-changed = [ "move-mouse monitor-lazy-center" ];
    on-window-detected = [
      {
        "if" = {
          app-id = "com.apple.Safari";
        };
        run = [
          "move-node-to-workspace 1"
        ];
      }
      {
        "if" = {
          app-id = "com.ardia.browser";
        };
        run = [
          "move-node-to-workspace 1"
        ];
      }
      {
        "if" = {
          app-id = "com.mitchellh.ghostty";
        };
        run = [
          "move-node-to-workspace 2"
        ];
      }
      {
        "if" = {
          app-id = "com.superlogical.rex";
        };
        run = [
          "move-node-to-workspace 2"
        ];
      }
      {
        "if" = {
          app-id = "md.obsidian";
        };
        run = [
          "move-node-to-workspace 3"
        ];
      }
      {
        "if" = {
          app-id = "com.apple.reminders";
        };
        run = [
          "move-node-to-workspace 3"
        ];
      }
      {
        "if" = {
          app-id = "com.tinyspeck.slackmacgap";
        };
        run = [
          "move-node-to-workspace 6"
        ];
      }
      {
        "if" = {
          app-id = "com.openai.codex";
        };
        run = [
          "move-node-to-workspace 7"
        ];
      }
      {
        "if" = {
          app-id = "com.t3tools.t3code";
        };
        run = [
          "move-node-to-workspace 7"
        ];
      }
      {
        "if" = {
          app-id = "com.todesktop.230313mzl4w4u92";
        };
        run = [
          "move-node-to-workspace 8"
        ];
      }
      {
        "if" = {
          app-id = "com.hnc.Discord";
        };
        run = [
          "move-node-to-workspace 8"
        ];
      }
      {
        "if" = {
          app-id = "com.spotify.client";
        };
        run = [
          "move-node-to-workspace 9"
        ];
      }
      {
        "if" = {
          app-id = "app.runefin.jellyfin";
        };
        run = [
          "move-node-to-workspace 9"
        ];
      }
      {
        "if" = {
          app-id = "net.imput.helium";
        };
        run = [
          "move-node-to-workspace 1"
        ];
      }
      {
        "if" = {
          app-id = "com.1password.1password";
        };
        run = [
          "move-node-to-workspace 5"
        ];
      }
      {
        "if" = {
          app-name-regex-substring = "qemu-system";
        };
        run = [
          "layout floating"
          "move-node-to-workspace 4"
        ];
      }
    ];
    # cause it's managed by home manager?? Or something idk...
    start-at-login = false;
    workspace-to-monitor-force-assignment = { };
  };
}
