{
  config,
  osConfig,
  pkgs,
  inputs,
  ...
}:
let
  # dotfiles from the my-configs flake input (read-only store path,
  # pinned in flake.lock)
  myConfigs = inputs.my-configs;
  # hiddify (proxy client)
  hiddify =
    let
      version = "4.1.1";
    in
    pkgs.appimageTools.wrapType2 {
      pname = "hiddify-app";
      version = version;
      src = pkgs.fetchurl {
        url = "https://github.com/hiddify/hiddify-app/releases/download/v${version}/Hiddify-Linux-x64-AppImage.AppImage";
        hash = "sha256-6yu2wIlxuY4tCgH8W2R+KboXsWYRScyfl+2g53v1vcM=";
      };
      extraPkgs =
        pkgs: with pkgs; [
          libepoxy
          zstd
        ];
    };
  orca =
    let
      version = "1.4.271";
    in
    pkgs.appimageTools.wrapType2 {
      pname = "orca";
      inherit version;
      src = pkgs.fetchurl {
        url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-linux.AppImage";
        hash = "sha256-90L4F+x3Te3XO7SlSrT1fNBs5ZCRCsRB9o1uQ/gbpFg=";
      };
    };
  wallpaper = "${myConfigs}/img/nixos-1.png";
  # primary monitor; the dwl, niri and hyprland configs below all derive from this
  monitorOutput = "HDMI-A-1";
  monitorResolution = "1920x1080";
  monitorRefreshHz = "120";
  mkWebApp =
    {
      name,
      url,
      icon,
    }:
    {
      inherit name icon;
      genericName = "Web Application";
      comment = "Open ${name} in a dedicated Brave window";
      exec = "${pkgs.new.brave}/bin/brave --app=${url}";
      terminal = false;
      categories = [
        "Network"
        "WebBrowser"
      ];
      startupNotify = true;
    };
in
{
  imports = [ ./modules/ghidra-home.nix ];
  home.stateVersion = "26.05";
  home.sessionPath = [
    "$HOME/.npm-global/bin"
    "$HOME/.local/bin"
    "${myConfigs}/rofi/scripts"
    "$HOME/.local/share/mise/shims"
  ];
  home.file = {
    ".config/rofi/config.rasi" = {
      source = "${myConfigs}/rofi/config.rasi";
    };
    ".local/bin/rofi-scripts" = {
      source = "${myConfigs}/rofi/scripts";
      recursive = true;
    };
    ".local/bin/start-dwl" = {
      text = ''
        #!/usr/bin/env bash

        if systemctl --user is-active -q dwl-session.scope; then
            systemctl --user stop dwl-session.scope
        fi
        if systemctl --user is-active -q wayland-session.target; then
            systemctl --user stop wayland-session.target
        fi

        systemd-run --user --scope --unit=dwl-session --collect dwl &

        # wait until socket is ready, then start services
        unset WAYLAND_DISPLAY
        while [ -z "$WAYLAND_DISPLAY" ]; do
            sleep 0.1
            export WAYLAND_DISPLAY=wayland-0
            if [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]; then
                echo "socket found"
                break
            fi
            unset WAYLAND_DISPLAY
        done

        systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP
        dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP
        systemctl --user start wayland-session.target
        # this requires wlr-randr
        wlr-randr --output ${monitorOutput} --mode ${monitorResolution}@${monitorRefreshHz}Hz

        while systemctl --user is-active -q dwl-session.scope; do
            sleep 1
        done
        # reset wayland-session so other services will work upon rerun
        systemctl --user stop wayland-session.target || true
      '';
      executable = true;
    };
    ".local/bin/start-hyprland-custom" = {
      text = ''
        #!/usr/bin/env bash

        if systemctl --user is-active -q hyprland-session.scope; then
            systemctl --user stop hyprland-session.scope
        fi
        if systemctl --user is-active -q wayland-session.target; then
            systemctl --user stop wayland-session.target
        fi

        export XDG_CURRENT_DESKTOP=Hyprland
        export XDG_SESSION_DESKTOP=Hyprland
        systemd-run --user --scope --unit=hyprland-session --collect start-hyprland &

        # wait until wayland socket is ready
        unset WAYLAND_DISPLAY
        for i in $(seq 1 50); do
            for sock in wayland-0 wayland-1; do
                if [ -S "$XDG_RUNTIME_DIR/$sock" ]; then
                    export WAYLAND_DISPLAY=$sock
                    break 2
                fi
            done
            sleep 0.1
        done

        systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP
        dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP
        systemctl --user start wayland-session.target

        while systemctl --user is-active -q hyprland-session.scope; do
            sleep 1
        done
        systemctl --user stop wayland-session.target || true
      '';
      executable = true;
    };
    ".local/bin/start-niri" = {
      text = ''
        #!/usr/bin/env bash

        if systemctl --user is-active -q niri-session.scope; then
            systemctl --user stop niri-session.scope
        fi
        if systemctl --user is-active -q wayland-session.target; then
            systemctl --user stop wayland-session.target
        fi

        export XDG_CURRENT_DESKTOP=niri
        export XDG_SESSION_DESKTOP=niri
        systemd-run --user --scope --unit=niri-session --collect niri &

        # wait until wayland socket is ready
        unset WAYLAND_DISPLAY
        for i in $(seq 1 50); do
            for sock in wayland-0 wayland-1; do
                if [ -S "$XDG_RUNTIME_DIR/$sock" ]; then
                    export WAYLAND_DISPLAY=$sock
                    break 2
                fi
            done
            sleep 0.1
        done

        systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP
        dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP
        systemctl --user start wayland-session.target

        while systemctl --user is-active -q niri-session.scope; do
            sleep 1
        done
        systemctl --user stop wayland-session.target || true
      '';
      executable = true;
    };
    ".local/bin/screenshot-region" = {
      text = ''
        #!/usr/bin/env bash
        set -u
        dir="$HOME/Pictures/screenshots"
        mkdir -p "$dir"
        region="$(slurp)" || exit 0
        file="$dir/$(date +%Y-%m-%d_%H-%M-%S-%3N)-region.png"
        if grim -g "$region" "$file"; then
            wl-copy < "$file"
            notify-send -i "$file" "Screenshot saved" "$file"
        else
            rm -f "$file"
            notify-send -u critical "Screenshot failed" "grim exited with an error"
            exit 1
        fi
      '';
      executable = true;
    };
    ".local/bin/flameshot-gui" = {
      text = ''
        #!/usr/bin/env bash
        # rofi exits right after spawning us; wait for it to go away plus the
        # compositor's close animation so it isn't in the capture
        for _ in $(seq 1 60); do
            pgrep -x rofi >/dev/null || break
            sleep 0.05
        done
        sleep 0.5
        exec flameshot gui
      '';
      executable = true;
    };
    ".local/bin/screenshot-fullscreen" = {
      text = ''
        #!/usr/bin/env bash
        set -u
        dir="$HOME/Pictures/screenshots"
        mkdir -p "$dir"
        file="$dir/$(date +%Y-%m-%d_%H-%M-%S-%3N)-full.png"
        if grim "$file"; then
            wl-copy < "$file"
            notify-send -i "$file" "Screenshot saved" "$file"
        else
            rm -f "$file"
            notify-send -u critical "Screenshot failed" "grim exited with an error"
            exit 1
        fi
      '';
      executable = true;
    };
    ".local/bin/record-region" = {
      text = ''
        #!/usr/bin/env bash
        # toggle a screen recording of a dragged region: the first run picks the
        # region and starts recording, the next run stops it and saves the file
        set -u

        # --- tweakables ---
        dir="$HOME/Videos/recordings"
        container="mp4" # file extension; picks the muxer
        fps="30"        # frame cap, not a fixed rate; both backends idle lower
        bitrate="2 MB"  # wl-screenrec only, bytes/s (2 MB is 16 Mbps)
        codec="avc"     # wl-screenrec only: avc, hevc, vp8, vp9, av1
        backend="auto"  # auto, wl-screenrec or wf-recorder
        # ------------------

        audio=0
        [ "''${1:-}" = "--audio" ] && audio=1

        runtime="''${XDG_RUNTIME_DIR:-/tmp}"
        pidfile="$runtime/record-region.pid"
        pathfile="$runtime/record-region.path"
        log="$runtime/record-region.log"

        # second invocation: stop the recorder started by the first one
        if [ -s "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null; then
            pid="$(cat "$pidfile")"
            file="$(cat "$pathfile" 2>/dev/null)"
            # SIGTERM makes both backends flush the encoder and write the
            # container trailer; SIGKILL would leave an unplayable file.
            # not SIGINT: `&` in a non-interactive shell starts the recorder
            # with SIGINT ignored, so it would never arrive
            kill -TERM "$pid"
            for _ in $(seq 1 100); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.1
            done
            if kill -0 "$pid" 2>/dev/null; then
                kill -KILL "$pid"
                notify-send -u critical "Recording truncated" \
                    "the recorder ignored SIGTERM; $file may not play"
            fi
            rm -f "$pidfile" "$pathfile"
            if [ -s "$file" ]; then
                wl-copy "$file"
                notify-send "Recording saved" "$file"
            else
                rm -f "$file"
                notify-send -u critical "Recording failed" "no video was written; see $log"
                exit 1
            fi
            exit 0
        fi
        rm -f "$pidfile" "$pathfile"

        region="$(slurp)" || exit 0
        # h264 rejects odd dimensions, so round the dragged box down to even
        read -r pos size <<<"$region"
        w="''${size%x*}"
        h="''${size#*x}"
        region="$pos $((w - w % 2))x$((h - h % 2))"

        if [ "$backend" = auto ]; then
            # wl-screenrec encodes on the GPU and needs a vaapi render node
            if [ -e /dev/dri/renderD128 ]; then
                backend=wl-screenrec
            else
                backend=wf-recorder
            fi
        fi

        mkdir -p "$dir"
        file="$dir/$(date +%Y-%m-%d_%H-%M-%S-%3N)-region.$container"

        case "$backend" in
            wl-screenrec)
                set -- wl-screenrec -g "$region" -f "$file" \
                    --codec "$codec" --max-fps "$fps" --bitrate "$bitrate"
                [ "$audio" = 1 ] && set -- "$@" --audio
                ;;
            wf-recorder)
                set -- wf-recorder -g "$region" -f "$file" -r "$fps"
                [ "$audio" = 1 ] && set -- "$@" -a
                ;;
            *)
                notify-send -u critical "Recording failed" "unknown backend: $backend"
                exit 1
                ;;
        esac

        # setsid detaches the recorder so it outlives this script
        setsid "$@" >"$log" 2>&1 &
        pid=$!
        printf '%s' "$pid" >"$pidfile"
        printf '%s' "$file" >"$pathfile"

        # a missing vaapi driver or a zero-sized region kills the backend right
        # away, so confirm it is alive before reporting that it records
        sleep 0.5
        if ! kill -0 "$pid" 2>/dev/null; then
            rm -f "$pidfile" "$pathfile" "$file"
            notify-send -u critical "Recording failed" "$backend exited at startup; see $log"
            exit 1
        fi
        notify-send "Recording $region" "$backend started; press the same key again to stop"
      '';
      executable = true;
    };
  };
  home.pointerCursor = {
    gtk.enable = true;
    x11.enable = true;
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
  };
  systemd.user.targets.wayland-session = {
    Unit = {
      Description = "Wayland compositor session";
      Documentation = [ "man:systemd.special(7)" ];
      BindsTo = [ "graphical-session.target" ];
      Wants = [ "graphical-session-pre.target" ];
      After = [ "graphical-session-pre.target" ];
    };
  };
  systemd.user.services.wayvnc = {
    Unit = {
      Description = "WayVNC server for Hyprland";
      ConditionEnvironment = "XDG_CURRENT_DESKTOP=Hyprland";
      PartOf = [ "wayland-session.target" ];
      After = [ "wayland-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.wayvnc}/bin/wayvnc --gpu --max-fps=60 0.0.0.0 5900";
      Restart = "always";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "wayland-session.target" ];
    };
  };
  # input method for dwl/hyprland/niri; package comes from i18n.inputMethod in configuration-linux.nix
  systemd.user.services.fcitx5 = {
    Unit = {
      Description = "Fcitx5 input method";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${osConfig.i18n.inputMethod.package}/bin/fcitx5 --replace";
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "wayland-session.target" ];
    };
  };
  systemd.user.services.quickshell = {
    Unit = {
      Description = "QuickShell";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.new.quickshell}/bin/quickshell";
      Restart = "on-failure";
      Environment = [
        "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin"
      ];
      UnsetEnvironment = [ "QT_QPA_PLATFORMTHEME" ];
    };
    Install = {
      WantedBy = [ "wayland-session.target" ];
    };
  };
  systemd.user.services.cliphist-text = {
    Unit = {
      Description = "Clipboard history recorder (text)";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --type text --watch ${pkgs.cliphist}/bin/cliphist store";
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "wayland-session.target" ];
    };
  };
  systemd.user.services.cliphist-image = {
    Unit = {
      Description = "Clipboard history recorder (image)";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --type image --watch ${pkgs.cliphist}/bin/cliphist store";
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "wayland-session.target" ];
    };
  };
  xdg.configFile = {
    "quickshell" = {
      source = "${myConfigs}/quickshell";
    };
    "niri/config.kdl" = {
      text = ''
        output "${monitorOutput}" {
            mode "${monitorResolution}@${monitorRefreshHz}.000"
            position x=0 y=0
        }

        environment {
            QT_QPA_PLATFORMTHEME "qt6ct"
            XCURSOR_THEME "Bibata-Modern-Classic"
            XCURSOR_SIZE "24"
        }

        prefer-no-csd

        input {
            keyboard {
                xkb {
                    layout "us"
                }
            }
        }

        layout {
            gaps 8
            focus-ring {
                width 2
                active-color "#33ccff"
                inactive-color "#595959"
            }
            border {
                off
            }
        }

        spawn-at-startup "gsettings" "set" "org.gnome.desktop.interface" "gtk-theme" "adw-gtk3-dark"
        spawn-at-startup "gsettings" "set" "org.gnome.desktop.interface" "color-scheme" "prefer-dark"
        spawn-at-startup "swaybg" "-i" "${wallpaper}" "-m" "fill"

        binds {
            Mod+Return { spawn "wezterm"; }
            Mod+E { spawn "dolphin"; }
            Mod+R { spawn "rofi" "-show" "drun"; }
            Mod+Shift+R { spawn "rofi" "-show" "run"; }
            Mod+C { close-window; }
            Mod+Shift+E { quit skip-confirmation=true; }
            Mod+F { fullscreen-window; }
            Mod+V { toggle-window-floating; }
            Mod+D { spawn "quickshell" "ipc" "call" "clipboard" "toggle"; }

            Mod+Left { focus-column-left; }
            Mod+Right { focus-column-right; }
            Mod+Up { focus-window-up; }
            Mod+Down { focus-window-down; }

            Mod+Shift+Left { move-column-left; }
            Mod+Shift+Right { move-column-right; }
            Mod+Shift+Up { move-window-up; }
            Mod+Shift+Down { move-window-down; }

            Mod+1 { focus-workspace 1; }
            Mod+2 { focus-workspace 2; }
            Mod+3 { focus-workspace 3; }
            Mod+4 { focus-workspace 4; }
            Mod+5 { focus-workspace 5; }
            Mod+6 { focus-workspace 6; }
            Mod+7 { focus-workspace 7; }
            Mod+8 { focus-workspace 8; }
            Mod+9 { focus-workspace 9; }
            Mod+0 { focus-workspace 10; }

            Mod+Shift+1 { move-window-to-workspace 1; }
            Mod+Shift+2 { move-window-to-workspace 2; }
            Mod+Shift+3 { move-window-to-workspace 3; }
            Mod+Shift+4 { move-window-to-workspace 4; }
            Mod+Shift+5 { move-window-to-workspace 5; }
            Mod+Shift+6 { move-window-to-workspace 6; }
            Mod+Shift+7 { move-window-to-workspace 7; }
            Mod+Shift+8 { move-window-to-workspace 8; }
            Mod+Shift+9 { move-window-to-workspace 9; }
            Mod+Shift+0 { move-window-to-workspace 10; }

            Print { spawn "screenshot-fullscreen"; }
            Shift+Print { spawn "screenshot-region"; }
            Mod+Print { spawn "record-region"; }

            Mod+Minus { set-column-width "-10%"; }
            Mod+Equal { set-column-width "+10%"; }
        }
      '';
    };
  };
  xdg.desktopEntries = builtins.mapAttrs (_: mkWebApp) (import ./web-apps.nix);
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "inode/directory" = [ "org.kde.dolphin.desktop" ];
      "application/x-directory" = [ "org.kde.dolphin.desktop" ];
    };
  };
  wayland.windowManager.hyprland = {
    enable = true;
    xwayland.enable = true;
    systemd.enable = false; # use custom start-hyprland script instead
    configType = "lua"; # Hyprland 0.55+ / home-manager 26.05 default
    extraConfig = ''
      local mod = "SUPER"

      -- Monitors: the primary output first, then an empty match to auto-detect the rest
      hl.monitor({ output = "${monitorOutput}", mode = "${monitorResolution}@${monitorRefreshHz}", position = "0x0", scale = 1 })
      hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

      -- Environment
      hl.env("XCURSOR_SIZE", "24")
      hl.env("HYPRCURSOR_SIZE", "24")
      hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

      hl.config({
        general = {
          gaps_in = 2,
          gaps_out = 4,
          border_size = 2,
          ["col.active_border"] = { colors = {"rgba(33ccffee)", "rgba(00ff99ee)"}, angle = 45 },
          ["col.inactive_border"] = "rgba(595959aa)",
          layout = "dwindle",
          allow_tearing = false,
        },
        decoration = {
          rounding = 0,
          blur = {
            enabled = true,
            size = 3,
            passes = 1,
          },
        },
        input = {
          kb_layout = "us",
          follow_mouse = 1,
          sensitivity = 0,
          touchpad = {
            natural_scroll = false,
          },
        },
        dwindle = {
          preserve_split = true,
        },
        master = {
          new_status = "master",
        },
        group = {
          groupbar = {
            gradients = false,
            ["col.active"] = "rgba(525252ff)",
            ["col.inactive"] = "rgba(101520aa)",
            text_color = "rgba(EBEBEBff)",
            height = 1,
            font_size = 14,
            text_offset = -10,
            indicator_height = 20,
          },
        },
        misc = {
          force_default_wallpaper = 0,
          disable_hyprland_logo = true,
        },
        animations = {
          enabled = true,
        },
      })

      -- Note: spring is not affected by speed parameter
      hl.curve("smooth", { type = "spring", mass = 1, stiffness = 1000, dampening = 90 })
      hl.curve("bouncy", { type = "spring", mass = 1, stiffness = 400, dampening = 32 })

      hl.animation({ leaf = "global",     enabled = true, speed = 3, spring = "smooth" })
      hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, spring = "smooth", style = "popin 80%" })
      hl.animation({ leaf = "workspaces", enabled = true, speed = 3, spring = "bouncy" })
      -- no animation for group
      hl.animation({ leaf = "fadeSwitch", enabled = false })

      -- Window rules
      hl.window_rule({ match = { class = "^(brave-browser|firefox)$" }, opacity = "0.9 0.9" })
      -- float + pin flameshot's fullscreen capture overlay
      hl.window_rule({
        match   = { class = "^(flameshot)$" },
        float   = true,
        pin     = true,
        no_anim = true,
        move    = { 0, 0 },
        monitor = "${monitorOutput}",
      })

      -- Keybinds
      hl.bind(mod .. " + Return", hl.dsp.exec_cmd("wezterm"))
      hl.bind(mod .. " + C", hl.dsp.window.close())
      hl.bind(mod .. " + M", hl.dsp.exit())
      hl.bind(mod .. " + E", hl.dsp.exec_cmd("dolphin"))
      hl.bind(mod .. " + V", hl.dsp.window.float())
      hl.bind(mod .. " + R", hl.dsp.exec_cmd("rofi -show drun"))
      hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("rofi -show run"))
      hl.bind(mod .. " + D", hl.dsp.exec_cmd("quickshell ipc call clipboard toggle"))
      hl.bind(mod .. " + P", hl.dsp.window.pseudo())
      hl.bind(mod .. " + J", hl.dsp.layout("togglesplit"))
      hl.bind(mod .. " + F", hl.dsp.window.fullscreen())

      hl.bind(mod .. " + left",  hl.dsp.focus({ direction = "l" }))
      hl.bind(mod .. " + right", hl.dsp.focus({ direction = "r" }))
      hl.bind(mod .. " + up",    hl.dsp.focus({ direction = "u" }))
      hl.bind(mod .. " + down",  hl.dsp.focus({ direction = "d" }))

      hl.bind(mod .. " + SHIFT + left",  hl.dsp.window.move({ direction = "l" }))
      hl.bind(mod .. " + SHIFT + right", hl.dsp.window.move({ direction = "r" }))
      hl.bind(mod .. " + SHIFT + up",    hl.dsp.window.move({ direction = "u" }))
      hl.bind(mod .. " + SHIFT + down",  hl.dsp.window.move({ direction = "d" }))

      hl.bind(mod .. " + SHIFT + G", hl.dsp.group.toggle())
      hl.bind(mod .. " + SHIFT + J", hl.dsp.group.next())
      hl.bind(mod .. " + SHIFT + K", hl.dsp.group.prev())
      hl.bind(mod .. " + CTRL + O", hl.dsp.window.move({ out_of_group = true }))

      -- pop the window out of its group first; a plain workspace move takes the whole group
      local function move_to_workspace(ws)
        return function()
          hl.dispatch(hl.dsp.window.move({ out_of_group = true }))
          hl.dispatch(hl.dsp.window.move({ workspace = ws }))
        end
      end

      for i = 1, 9 do
        hl.bind(mod .. " + " .. i, hl.dsp.focus({ workspace = i }))
        hl.bind(mod .. " + SHIFT + " .. i, move_to_workspace(i))
        hl.bind(mod .. " + SHIFT + CTRL + " .. i, hl.dsp.window.move({ workspace = i }))
      end
      hl.bind(mod .. " + 0", hl.dsp.focus({ workspace = 10 }))
      hl.bind(mod .. " + SHIFT + 0", move_to_workspace(10))
      hl.bind(mod .. " + SHIFT + CTRL + 0", hl.dsp.window.move({ workspace = 10 }))

      hl.bind(mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
      hl.bind(mod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

      hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
      hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

      hl.bind("Print",         hl.dsp.exec_cmd("screenshot-fullscreen"))
      hl.bind("SHIFT + Print", hl.dsp.exec_cmd("screenshot-region"))
      hl.bind(mod .. " + Print",  hl.dsp.exec_cmd("record-region"))

      -- Resize submap
      hl.bind("ALT + R", hl.dsp.submap("resize"))
      hl.define_submap("resize", function()
        hl.bind("right", hl.dsp.window.resize({ x = 10,  y = 0,   relative = true }), { repeating = true })
        hl.bind("left",  hl.dsp.window.resize({ x = -10, y = 0,   relative = true }), { repeating = true })
        hl.bind("up",    hl.dsp.window.resize({ x = 0,   y = -10, relative = true }), { repeating = true })
        hl.bind("down",  hl.dsp.window.resize({ x = 0,   y = 10,  relative = true }), { repeating = true })
        hl.bind("escape", hl.dsp.submap("reset"))
      end)

      -- Disable local keybinds while controlling a remote desktop.
      hl.bind(mod .. " + F12", hl.dsp.submap("passthrough"))
      hl.define_submap("passthrough", function()
        hl.bind(mod .. " + F12", hl.dsp.submap("reset"))
      end)

      -- Autostart (exec-once equivalents)
      hl.on("hyprland.start", function()
        hl.exec_cmd([[gsettings set org.gnome.desktop.interface gtk-theme "adw-gtk3-dark"]])
        hl.exec_cmd([[gsettings set org.gnome.desktop.interface color-scheme "prefer-dark"]])
        hl.exec_cmd("swaybg -i '${wallpaper}' -m fill")
      end)
    '';
  };

  services.mako = {
    enable = true;
  };
  gtk = {
    enable = true;
    theme = {
      name = "adw-gtk3-dark";
      package = pkgs.adw-gtk3;
    };
    gtk3.extraConfig = {
      "gtk-application-prefer-dark-theme" = true;
    };
    gtk4.theme = {
      name = "adw-gtk3-dark";
      package = pkgs.adw-gtk3;
    };
    gtk4.extraConfig = {
      "gtk-application-prefer-dark-theme" = true;
    };
  };
  programs.i3status = {
    enable = true;
    general = {
      output_format = "none";
      interval = 1;
    };
    modules = {
      "wireless _first_" = {
        position = 1;
        settings = {
          format_up = "W: (%quality at %essid) %ip";
          format_down = "W: down";
        };
      };
      "ethernet _first_" = {
        position = 2;
        settings = {
          format_up = "E: %ip";
          format_down = "E: down";
        };
      };
      cpu_usage = {
        position = 3;
        settings = {
          format = "CPU: %usage";
        };
      };
      "cpu_temperature 0" = {
        position = 4;
        settings = {
          format = "T: %degrees °C";
          path = "/sys/class/hwmon/hwmon2/temp1_input";
        };
      };
      memory = {
        position = 5;
        settings = {
          format = "RAM: %used/%total";
        };
      };
      "tztime local" = {
        position = 6;
        settings = {
          format = "%Y-%m-%d %H:%M:%S";
        };
      };
      "battery 0" = {
        position = 7;
        settings = {
          format = "%status %percentage %remaining %emptytime";
          format_down = "No battery";
          status_chr = "⚡ CHR";
          status_bat = "🔋 BAT";
          status_unk = "? UNK";
          status_full = "☻ FULL";
          status_idle = "☻ IDLE";
          path = "/sys/class/power_supply/BAT%d/uevent";
          low_threshold = 10;
        };
      };
    };
  };
  programs.codexDesktopLinux = {
    enable = true;
  };
  home.packages = with pkgs; [
    # dotfiles: chezmoi applies my-configs/home-chezmoi; home-manager keeps only
    # desktop-session files and packages
    chezmoi
    # shell; atuin/zoxide/delta/eza and friends come from mise
    mise
    nushell
    starship
    direnv
    oh-my-zsh
    zsh-vi-mode
    zsh-autosuggestions
    zsh-syntax-highlighting
    # useful tools; fzf/ripgrep/fd/gh/jq/bat/eza come from mise
    inputs.ufetch.packages.${pkgs.stdenv.hostPlatform.system}.default
    tigervnc
    wlr-randr
    alsa-utils
    rofi
    lazygit
    btop
    rclone
    new.yazi
    new.quickshell
    new.wlroots_0_19
    wl-clipboard
    cliphist
    swaybg
    unstable.television
    zip
    unzip
    worktrunk
    # vps
    hiddify
    # agent IDE
    orca
    # notes
    unstable.obsidian
    # screenshot / screen recording
    grim
    slurp
    flameshot
    # wl-screenrec encodes on the GPU, wf-recorder is the software fallback
    wl-screenrec
    wf-recorder
    # terms
    new.kitty
    new.wezterm
    # theming
    qt6Packages.qt6ct
    # gui apps
    claude-desktop-fhs
    vscode
    gimp
    krita
    unstable.code-cursor
    new.brave
    helium
    kdePackages.dolphin
    kdePackages.gwenview
    kdePackages.konsole
    unstable.vial
    unstable.discord
    unstable.telegram-desktop
    thunderbird
    # agent sandboxes; `sbx` needs the docker daemon from configuration-linux.nix
    new.docker-sbx
    # c/c++
    clang-tools
    gcc-unwrapped
    gdb
    lldb
    ccache
    # rust
    cargo
    rustc
    rust-analyzer
    # python; pyright comes from mise
    unstable.python3
    unstable.python3Packages.pip
    unstable.python3Packages.virtualenv
    # notification
    libnotify
    # dev deps
    libxml2
    libxml2.dev
    # others
    ffmpeg
    mc # file explorer
    kdePackages.okular
    libreoffice
  ];
}
