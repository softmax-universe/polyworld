#!/bin/sh
# Builds "Light vs Dark.app", an unsigned macOS app for this checkout.
#
#   games/light_vs_dark/macos/build_app.sh [output directory]
#
# The app is a launcher for a development checkout, not a package to hand
# out. The game loads its art from ../polyworld_art and other files from the
# repository, so the app starts the game with this checkout as its working
# directory. Move the checkout and you must build the app again.
#
# POLYWORLD_DEPS names the folder that holds the dependencies of nimby.lock.
# It defaults to the folder beside this repository, as config.nims does.
#
# The app is built with the cogent (-d:cogent), which needs the aide-sdk
# checkout and a windy with WebSocket subprotocols: see docs/cogents.md.
# When WINDY_PATH is not set and ../windy-protocols exists, that one is used.
set -eu

root=$(cd "$(dirname "$0")/../../.." && pwd)
out=${1:-"$root/build"}
app="$out/Light vs Dark.app"

if [ ! -d "$root/../polyworld_art" ]; then
  echo "Missing $root/../polyworld_art. See 'Run locally' in readme.md." >&2
  exit 1
fi

if [ -z "${WINDY_PATH:-}" ] && [ -d "$root/../windy-protocols/src" ]; then
  export WINDY_PATH="$root/../windy-protocols/src"
fi

mkdir -p "$app/Contents/MacOS"
(cd "$root" && nim c -d:release -d:cogent --hints:off \
  -o:"$app/Contents/MacOS/lvd" games/light_vs_dark/lvd.nim)

# The launcher sets the working directory the game expects.
cat > "$app/Contents/MacOS/Light vs Dark" <<LAUNCHER
#!/bin/sh
cd "$root" || exit 1
exec "\$(dirname "\$0")/lvd" "\$@"
LAUNCHER
chmod +x "$app/Contents/MacOS/Light vs Dark"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Light vs Dark</string>
  <key>CFBundleDisplayName</key><string>Light vs Dark</string>
  <key>CFBundleIdentifier</key><string>com.softmax.polyworld.lvd</string>
  <key>CFBundleExecutable</key><string>Light vs Dark</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "Built $app"
