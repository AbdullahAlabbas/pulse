#!/bin/bash
# Builds Pulse.app into build/. Pass --install to copy it to /Applications and launch it.
#
# Signing: put `PULSE_SIGN_IDENTITY="<name or hash>"` in a `.signing` file (ignored by git), using a certificate from
# `security find-identity -v -p codesigning`. Without one the app is signed ad hoc. That works, but macOS treats
# every rebuild as a new app and asks again for Accessibility and Keychain access.
set -euo pipefail
cd "$(dirname "$0")"
[[ -f .signing ]] && source .signing
IDENTITY="${PULSE_SIGN_IDENTITY:--}"

swift build -c release
APP=build/Pulse.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Pulse "$APP/Contents/MacOS/Pulse"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sips -z 96 96 branding/mascot.png --out "$APP/Contents/Resources/Mascot.png" >/dev/null
codesign --force --sign "$IDENTITY" "$APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Pulse || true
  while pgrep -x Pulse >/dev/null; do sleep 0.2; done
  rm -rf /Applications/Pulse.app
  cp -R "$APP" /Applications/Pulse.app
  open /Applications/Pulse.app 2>/dev/null || { sleep 1; open /Applications/Pulse.app; } # Launch Services can briefly refuse right after a quit
fi
