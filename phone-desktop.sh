#!/data/data/com.termux/files/usr/bin/bash
# phone-desktop.sh — 0xDaVinci
#
# Turns an Android phone into a Linux desktop (Debian + XFCE) with VS Code. No root.
# Run inside Termux:
#
#     curl -sL https://davinci0x01.github.io/phone-desktop.sh | bash
#
# Then start the desktop any time with:   desktop
#
# What it does, in order (read it before you run it):
#   1. Switches Termux to its official mirror and updates its packages.
#   2. Installs Termux:X11 (display server), PulseAudio (sound) and proot-distro.
#   3. Installs Debian inside Termux with proot-distro (no root needed).
#   4. Inside Debian: installs the XFCE desktop, Firefox, Python 3 and VS Code (official build from code.visualstudio.com).
#   5. Adds the VS Code Python extension, and two commands: `desktop` (in Termux) and `code` (in Debian,
#      with the flags VS Code needs to run here). `desktop` also starts the sound server.
# Nothing outside Termux's own folder is touched. Safe to run again on an existing install: it only adds what's missing.

main() {
  set -e
  local B="\033[1m" D="\033[2m" R="\033[0m"
  step() { printf "\n${B}[%s/5] %s${R}\n" "$1" "$2"; }
  die()  { printf "\n${B}error:${R} %s\n" "$1"; exit 1; }

  [ -n "$PREFIX" ] && [ -d /data/data/com.termux ] || die "run this inside Termux."
  case "$(uname -m)" in
    aarch64)        VSC_ARCH=arm64 ;;
    armv7l|armv8l)  VSC_ARCH=armhf ;;
    *) die "unsupported CPU: $(uname -m)" ;;
  esac

  local APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  export DEBIAN_FRONTEND=noninteractive

  step 1 "Updating Termux"
  # Use the official Termux mirror (Cloudflare, fast everywhere) instead of a random one —
  # same as choosing it in `termux-change-repo`.
  [ -f "$PREFIX/etc/termux/mirrors/default" ] && ln -sfn "$PREFIX/etc/termux/mirrors/default" "$PREFIX/etc/termux/chosen_mirrors"
  pkg update -y </dev/null
  apt-get "${APT_OPTS[@]}" full-upgrade </dev/null

  step 2 "Installing Termux:X11, PulseAudio and proot-distro"
  apt-get "${APT_OPTS[@]}" install x11-repo </dev/null
  apt-get update </dev/null
  # PulseAudio runs in Termux and plays through Android; Debian's apps send their sound to it over 127.0.0.1.
  apt-get "${APT_OPTS[@]}" install termux-x11-nightly pulseaudio proot-distro </dev/null

  step 3 "Installing Debian"
  if proot-distro login debian -- true </dev/null >/dev/null 2>&1; then
    printf "${D}debian already installed — skipping${R}\n"
  else
    proot-distro install debian </dev/null
  fi

  step 4 "Installing the desktop, Firefox, Python and VS Code (the longest step)"
  # Passed as an argument (not a file): proot-distro's rootfs path differs between versions.
  local INNER
  INNER=$(cat <<EOF
set -e
export DEBIAN_FRONTEND=noninteractive
APT="apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
apt-get update
# full desktop with its recommended packages (wallpaper, icons, notifications…) + a browser
\$APT install xfce4 xfce4-terminal mousepad ristretto xfce4-screenshooter xfce4-taskmanager dbus-x11 firefox-esr wget ca-certificates python3 python3-pip
# sound: PulseAudio client tools, and ALSA-only apps routed to PulseAudio too (the server address comes from \$PULSE_SERVER)
\$APT install pulseaudio-utils libasound2-plugins
[ -f /etc/asound.conf ] || printf 'pcm.!default pulse\nctl.!default pulse\n' > /etc/asound.conf
if ! [ -x /usr/share/code/code ]; then
  echo "code code/add-microsoft-repo boolean false" | debconf-set-selections
  wget -q --show-progress -O /tmp/code.deb "https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-$VSC_ARCH"
  \$APT install /tmp/code.deb
  rm -f /tmp/code.deb
fi
# VS Code runs as root here: it needs --no-sandbox and its own data folder.
cat > /usr/local/bin/code <<'W'
#!/bin/sh
exec /usr/share/code/bin/code --no-sandbox --user-data-dir=/root/.config/Code "\$@"
W
chmod +x /usr/local/bin/code
# launcher name changed across VS Code versions (code.desktop → com.microsoft.VSCode.desktop)
DESK=\$(ls /usr/share/applications/com.microsoft.VSCode.desktop /usr/share/applications/code.desktop 2>/dev/null | head -n1)
mkdir -p /root/Desktop /root/.config/Code/User
if [ -n "\$DESK" ]; then
  sed -i 's|^Exec=/usr/share/code/code|Exec=/usr/local/bin/code|' "\$DESK"
  cp "\$DESK" /root/Desktop/vscode.desktop
  chmod +x /root/Desktop/vscode.desktop
fi
[ -f /root/.config/Code/User/settings.json ] || cat > /root/.config/Code/User/settings.json <<'J'
{
  "workbench.startupEditor": "none",
  "security.workspace.trust.enabled": false,
  "chat.disableAIFeatures": true,
  "python.languageServer": "None",
  "python.defaultInterpreterPath": "/usr/bin/python3",
  "telemetry.telemetryLevel": "off",
  "extensions.ignoreRecommendations": true,
  "window.zoomLevel": 0
}
J
# XFCE refuses to run desktop launchers it hasn't been told to trust ("Untrusted application launcher").
# Trust ours at every session start (needs the running session, so it can't be done at install time).
cat > /usr/local/bin/dv-trust-desktop <<'T'
#!/bin/sh
sleep 4
for f in /root/Desktop/*.desktop; do
  [ -f "\$f" ] && gio set "\$f" metadata::xfce-exe-checksum "\$(sha256sum "\$f" | cut -d' ' -f1)" 2>/dev/null
done
T
chmod +x /usr/local/bin/dv-trust-desktop
mkdir -p /root/.config/autostart
cat > /root/.config/autostart/dv-trust-desktop.desktop <<'A'
[Desktop Entry]
Type=Application
Name=Trust desktop launchers
Exec=/usr/local/bin/dv-trust-desktop
NoDisplay=true
A
# desktop icons open with a single tap (double-tap is awkward on a touchscreen)
X=/root/.config/xfce4/xfconf/xfce-perchannel-xml
mkdir -p "\$X"
[ -f "\$X/xfce4-desktop.xml" ] || cat > "\$X/xfce4-desktop.xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="desktop-icons" type="empty">
    <property name="single-click" type="bool" value="true"/>
  </property>
</channel>
X
# panel "Web Browser" launcher → Firefox (otherwise XFCE asks which browser to use)
mkdir -p /root/.config/xfce4
grep -q '^WebBrowser=' /root/.config/xfce4/helpers.rc 2>/dev/null || echo 'WebBrowser=firefox' >> /root/.config/xfce4/helpers.rc
# Python extension: adds the ▷ "Run Python File" button
/usr/local/bin/code --list-extensions 2>/dev/null | grep -qi '^ms-python.python\$' ||
  /usr/local/bin/code --install-extension ms-python.python --force || echo "(Python extension: install it later from the Extensions tab)"
[ -f /root/hello.py ] || echo 'print("hello from my phone")' > /root/hello.py
EOF
)
  proot-distro login debian -- bash -c "$INNER" </dev/null

  step 5 "Adding the 'desktop' command"
  cat > "$PREFIX/bin/desktop" <<'EOF'
#!/data/data/com.termux/files/usr/bin/bash
# desktop — start the Linux desktop (0xDaVinci phone-desktop)
# stop a display server left from a previous session (process name differs across Android versions)
pkill -f 'termux-x11 com.termux.x11' >/dev/null 2>&1 || true
pkill -f com.termux.x11.CmdEntryPoint >/dev/null 2>&1 || true
sleep 1
rm -rf "$PREFIX/tmp/.X0-lock" "$PREFIX/tmp/.X11-unix/X0"
termux-x11 :0 >/dev/null 2>&1 &
sleep 2
am start --user 0 -n com.termux.x11/com.termux.x11.MainActivity >/dev/null 2>&1 || true
# sound server: plays through Android, accepts Debian's apps on 127.0.0.1 only
pulseaudio --kill >/dev/null 2>&1 || true
for _ in 1 2 3 4 5; do pulseaudio --check 2>/dev/null || break; sleep 0.5; done
pulseaudio --start --exit-idle-time=-1 \
  --load="module-native-protocol-tcp auth-ip-acl=127.0.0.1 auth-anonymous=1" >/dev/null 2>&1 || true
proot-distro login debian --shared-tmp -- env DISPLAY=:0 PULSE_SERVER=tcp:127.0.0.1 MOZ_FAKE_NO_SANDBOX=1 \
  dbus-launch --exit-with-session startxfce4 >/dev/null 2>&1
EOF
  chmod +x "$PREFIX/bin/desktop"

  printf "\n${B}done.${R} start the desktop with:\n\n    desktop\n\n"
}

main "$@"
