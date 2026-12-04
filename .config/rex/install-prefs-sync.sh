#!/bin/sh
#
# Install the LaunchAgent that exports Rex app preferences and shortcuts to
# dotfiles and commits only those snapshot files locally when changed.
#
#   .config/rex/install-prefs-sync.sh            install or reinstall
#   .config/rex/install-prefs-sync.sh --remove   stop and remove
#
# Log: ~/Library/Logs/rex-prefs-sync.log

set -eu

label=dev.rex.prefs-sync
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

script="$HOME/.config/rex/sync-preferences.py"
[ -x "$script" ] || { echo "missing executable $script; link the rex config first" >&2; exit 1; }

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
    <string>/usr/bin/python3</string>
    <string>$script</string>
    <string>export</string>
    <string>--commit</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin</string>
  </dict>
  <key>WatchPaths</key>
  <array>
    <string>$HOME/Library/Preferences/com.superlogical.rex.plist</string>
    <string>$HOME/Library/Application Support/com.superlogical.rex/Shortcuts/shortcuts.json</string>
  </array>
  <key>StartInterval</key>
  <integer>300</integer>
  <key>ThrottleInterval</key>
  <integer>300</integer>
  <key>StandardOutPath</key>
  <string>$HOME/Library/Logs/rex-prefs-sync.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/Library/Logs/rex-prefs-sync.log</string>
</dict>
</plist>
EOF

plutil -lint "$plist" >/dev/null
launchctl bootstrap "$domain" "$plist"
echo "installed $label ($plist)"
