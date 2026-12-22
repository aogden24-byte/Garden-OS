#!/bin/zsh
# Build a Release copy of Garden OS into ~/Applications so it can be launched (and found by the MCP bridge) by bundle id.
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate >/dev/null
xcodebuild -project GardenOS.xcodeproj -scheme GardenOS -configuration Release -derivedDataPath build/DerivedData build | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
mkdir -p "$HOME/Applications"
pkill -f "Garden OS.app/Contents/MacOS/Garden OS" || true
rm -rf "$HOME/Applications/Garden OS.app"
cp -R "build/DerivedData/Build/Products/Release/Garden OS.app" "$HOME/Applications/"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$HOME/Applications/Garden OS.app"
open "$HOME/Applications/Garden OS.app"
echo "Installed to ~/Applications/Garden OS.app"
