#!/bin/bash
# Builds Build Your TCP and assembles "build/Build Your TCP.app".
#   ./build.sh          build (release)
#   ./build.sh debug    build in debug mode
#   ./build.sh run      build, close any running instance, and launch the new one
#   ./build.sh run -route network   open directly on a screen (welcome, network, sender,
#                                   challenges, checkpoint:<id>, reading:<id>)
#   ./build.sh run -route sender -scenario janela -step 60
#                                   open the lab on a scenario (handshake, perda, janela,
#                                   roteamento, desafio-rajada, ...) and step
#   ./build.sh run -lang pt         override display language (en, pt)
#   ./build.sh run -appearance light   override appearance (light, dark, light-hc, dark-hc)
#   ./build.sh run -window 1100x680    open the window at a given size (never below minimum)
#   ./build.sh run -route checkpoint:sender -test solution
#                                   run tests with the solution (or starter, or a .ts file)
#                                   without writing to progress; on challenges, runs all challenges
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=release
[ "${1:-}" = "debug" ] && CONFIG=debug

echo "Building ($CONFIG)..."
swift build -c "$CONFIG" --product BuildYourTCP
BIN=$(swift build -c "$CONFIG" --show-bin-path)/BuildYourTCP

APP="build/Build Your TCP.app"
rm -rf "$APP" "build/TCP do zero.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp "$BIN" "$APP/Contents/MacOS/BuildYourTCP"
cp -R Resources/. "$APP/Contents/Resources/"
# Layered Icon Composer icon becomes Assets.car (with macOS 26 glass) plus a fallback .icns.
Icon/compile.sh
cp Icon/out/Assets.car Icon/out/AppIcon.icns "$APP/Contents/Resources/"

codesign --force --sign - "$APP" >/dev/null
# Without this, Finder and the Dock can keep caching the icon from the previous build.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
echo "Ready: $APP"

if [ "${1:-}" = "run" ]; then
  pkill -x BuildYourTCP 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x BuildYourTCP >/dev/null || break
    sleep 0.2
  done
  # LaunchServices takes about 1 s to release the closed app; before that, open returns -600.
  for attempt in 1 2 3 4; do
    open "$APP" --args "${@:2}" 2>/dev/null && break
    if [ "$attempt" = 4 ]; then
      echo "Could not open $APP. Try: open \"$APP\"" >&2
      exit 1
    fi
    sleep 1
  done
fi
