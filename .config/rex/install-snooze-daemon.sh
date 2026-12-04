#!/bin/sh
#
# Install the LaunchAgent that runs snooze-daemon.lua, which wakes snoozed Rex
# tabs when their time is up. The plist holds absolute paths for this machine
# (home directory, rex binary), so it is generated here instead of linked.
#
#   .config/rex/install-snooze-daemon.sh            install or reinstall
#   .config/rex/install-snooze-daemon.sh --remove   stop and remove
#
# Log: ~/Library/Logs/rex-snooze-daemon.log

set -eu

label=dev.rex.snooze-daemon
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"

if launchctl print "$domain/$label" >/dev/null 2>&1; then
  launchctl bootout "$domain/$label"
fi

if [ "${1:-}" = "--remove" ]; then
  rm -f "$plist"
  echo "removed $label"
  exit 0
fi

rex=$(command -v rex) || { echo "rex is not on PATH" >&2; exit 1; }
script="$HOME/.config/rex/snooze-daemon.lua"
[ -f "$script" ] || { echo "missing $script; link the rex config first" >&2; exit 1; }

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$rex</string>
    <string>do</string>
    <string>$script</string>
    <string>--all</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>30</integer>
  <key>StandardOutPath</key>
  <string>$HOME/Library/Logs/rex-snooze-daemon.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/Library/Logs/rex-snooze-daemon.log</string>
</dict>
</plist>
EOF

plutil -lint "$plist" >/dev/null
launchctl bootstrap "$domain" "$plist"
echo "installed $label ($plist)"
