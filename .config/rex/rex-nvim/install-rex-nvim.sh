#!/bin/sh
#
# Build ~/Applications/RexNvim.app and register it as the default macOS handler
# for code, config, and Markdown files so clicking file:// links in Rex opens
# them in nvim in a new Rex split pane (with #L<line> jump support).
#
#   .config/rex/rex-nvim/install-rex-nvim.sh            build, install, register defaults
#   .config/rex/rex-nvim/install-rex-nvim.sh --no-defaults  build and install only
#   .config/rex/rex-nvim/install-rex-nvim.sh --remove   remove RexNvim.app
#
# Log (errors only): ~/Library/Logs/rex-nvim-opener.log

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
APP_DIR="$HOME/Applications/RexNvim.app"
BUNDLE_ID="dev.rex.nvim-opener"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if [ "${1:-}" = "--remove" ]; then
  if [ -d "$APP_DIR" ]; then
    "$LSREGISTER" -u "$APP_DIR" >/dev/null 2>&1 || true
    rm -rf "$APP_DIR"
    echo "removed $APP_DIR"
  else
    echo "not installed: $APP_DIR"
  fi
  exit 0
fi

command -v swiftc >/dev/null 2>&1 || { echo "swiftc not found (install Xcode Command Line Tools)" >&2; exit 1; }

mkdir -p "$APP_DIR/Contents/MacOS"

cat >"$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>RexNvim</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>RexNvim</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSUIElement</key>
  <true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>CFBundleURLName</key>
      <string>dev.rex.yazi-opener</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>yazi</string>
      </array>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Markdown Document</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>LSHandlerRank</key>
      <string>Owner</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>md</string>
        <string>markdown</string>
        <string>mdown</string>
        <string>mdx</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Source Code and Config (UTI)</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>LSHandlerRank</key>
      <string>Default</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>net.daringfireball.markdown</string>
        <string>public.text</string>
        <string>public.plain-text</string>
        <string>public.utf8-plain-text</string>
        <string>public.source-code</string>
        <string>public.script</string>
        <string>public.shell-script</string>
        <string>public.zsh-script</string>
        <string>public.bash-script</string>
        <string>public.python-script</string>
        <string>public.ruby-script</string>
        <string>public.php-script</string>
        <string>public.swift-source</string>
        <string>public.c-source</string>
        <string>public.c-header</string>
        <string>public.c-plus-plus-source</string>
        <string>public.c-plus-plus-header</string>
        <string>public.objective-c-source</string>
        <string>public.objective-c-plus-plus-source</string>
        <string>com.netscape.javascript-source</string>
        <string>public.typescript-source</string>
        <string>public.json</string>
        <string>public.yaml</string>
        <string>public.toml</string>
        <string>public.mpeg-2-transport-stream</string>
        <string>public.xml</string>
        <string>public.css</string>
        <string>public.comma-separated-values-text</string>
        <string>public.log</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Source Code and Config (Extensions)</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>LSHandlerRank</key>
      <string>Default</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>txt</string>
        <string>lua</string><string>py</string><string>ts</string><string>tsx</string>
        <string>js</string><string>jsx</string><string>mjs</string><string>cjs</string>
        <string>json</string><string>jsonc</string><string>yaml</string><string>yml</string>
        <string>toml</string><string>sh</string><string>zsh</string><string>bash</string>
        <string>fish</string><string>css</string><string>scss</string><string>less</string>
        <string>xml</string><string>sql</string>
        <string>rs</string><string>go</string><string>swift</string><string>c</string>
        <string>h</string><string>cpp</string><string>hpp</string><string>m</string>
        <string>mm</string><string>rb</string><string>java</string><string>kt</string>
        <string>dart</string><string>php</string><string>vim</string><string>ex</string>
        <string>exs</string><string>ini</string><string>conf</string><string>cfg</string>
        <string>env</string><string>csv</string><string>log</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
EOF

swiftc -O -parse-as-library \
  -framework AppKit -framework Foundation \
  "$SCRIPT_DIR/main.swift" \
  -o "$APP_DIR/Contents/MacOS/RexNvim"

codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true
"$LSREGISTER" -f "$APP_DIR"
echo "installed $APP_DIR ($BUNDLE_ID)"

if [ "${1:-}" = "--no-defaults" ]; then
  exit 0
fi

# Register RexNvim.app as the default macOS handler for code, config, and Markdown files.
# Leaves folders (Finder.app) and web links (Chrome) untouched.
/usr/bin/swift - "$BUNDLE_ID" <<'SWIFT'
import CoreServices
import Foundation
import UniformTypeIdentifiers

let bundleID = CommandLine.arguments[1] as CFString

let extensions = [
  "md", "markdown", "mdx", "txt",
  "lua", "py", "ts", "tsx", "js", "jsx", "mjs", "cjs",
  "json", "jsonc", "yaml", "yml", "toml",
  "sh", "zsh", "bash", "fish",
  "css", "scss", "less", "xml", "svg", "sql",
  "rs", "go", "swift", "c", "h", "cpp", "hpp", "m", "mm",
  "rb", "java", "kt", "dart", "php", "vim", "ex", "exs",
  "ini", "conf", "cfg", "env", "csv", "log",
]

var types: [UTType] = [
  .plainText,
  .sourceCode,
  .json,
  .yaml,
  .shellScript,
  .pythonScript,
]
if let md = UTType("net.daringfireball.markdown") {
  types.append(md)
}

var seen = Set(types.map(\.identifier))
for ext in extensions {
  if let t = UTType(filenameExtension: ext), !seen.contains(t.identifier) {
    seen.insert(t.identifier)
    types.append(t)
  }
}

var failed = 0
for t in types {
  let status = LSSetDefaultRoleHandlerForContentType(t.identifier as CFString, .all, bundleID)
  if status != noErr {
    fputs("warn: \(t.identifier): OSStatus \(status)\n", stderr)
    failed += 1
  }
}
let schemeStatus = LSSetDefaultHandlerForURLScheme("yazi" as CFString, bundleID)
if schemeStatus != noErr {
  fputs("warn: yazi:// scheme: OSStatus \(schemeStatus)\n", stderr)
}
print("registered \(types.count - failed)/\(types.count) content types + yazi:// -> \(bundleID)")
SWIFT
