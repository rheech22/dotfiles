#!/bin/sh
#
# Install the LaunchAgent that runs daily worktree Cold GC (gitignored build/dev
# caches) and Safe Full GC (clean, merged/gone, unlocked, inactive worktrees and
# local branches).
#
#   .config/rex/install-worktree-gc.sh            install or reinstall
#   .config/rex/install-worktree-gc.sh --remove   stop and remove
#
# Log: ~/Library/Logs/rex-worktree-gc.log

set -eu

label=dev.rex.worktree-gc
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

script="$HOME/.config/rex/worktree-gc.py"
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
    <string>gc</string>
    <string>--fetch</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin</string>
  </dict>
  <key>StartInterval</key>
  <integer>86400</integer>
  <key>StandardOutPath</key>
  <string>$HOME/Library/Logs/rex-worktree-gc.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/Library/Logs/rex-worktree-gc.log</string>
</dict>
</plist>
EOF

plutil -lint "$plist" >/dev/null
launchctl bootstrap "$domain" "$plist"
echo "installed $label ($plist)"
