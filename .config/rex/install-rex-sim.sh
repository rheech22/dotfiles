#!/bin/sh
#
# Install or update wobsoriano/rex-sim into ~/.local/share/rex-sim and
# pre-install its Node dependencies (sharp) so the first Rex pane opens
# immediately.
#
#   .config/rex/install-rex-sim.sh            install or update
#   .config/rex/install-rex-sim.sh --remove   remove installed copy

set -eu

repo="https://github.com/wobsoriano/rex-sim.git"
dir="$HOME/.local/share/rex-sim"

if [ "${1:-}" = "--remove" ]; then
  rm -rf "$dir"
  echo "removed $dir"
  exit 0
fi

command -v git >/dev/null 2>&1 || { echo "git is not on PATH" >&2; exit 1; }

if [ -x /opt/homebrew/bin/npm ]; then
  npm_bin=/opt/homebrew/bin/npm
  PATH="/opt/homebrew/bin:$PATH"
  export PATH
else
  npm_bin=$(command -v npm) || { echo "npm is not on PATH" >&2; exit 1; }
fi

if [ -d "$dir/.git" ]; then
  git -C "$dir" pull --ff-only
elif [ -e "$dir" ]; then
  echo "$dir exists and is not a git repository" >&2
  exit 1
else
  mkdir -p "$(dirname "$dir")"
  git clone "$repo" "$dir"
fi

(cd "$dir" && "$npm_bin" install --omit=dev)

echo "installed rex-sim ($dir)"
