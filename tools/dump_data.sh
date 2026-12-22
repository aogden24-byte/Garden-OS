#!/bin/zsh
# Regenerate custom_components/garden_os/data/knowledge.json from the Swift sources.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
{ echo "import Foundation"; echo "import CoreLocation"; sed -n "/^enum Home/,/^}/p" GardenOS/App/GardenOSApp.swift; } > "$OUT/home.swift"
cp tools/dump_data.swift "$OUT/main.swift"
swiftc -swift-version 5 -O -o "$OUT/dump" GardenOS/Models/*.swift GardenOS/Data/*.swift GardenOS/Services/*.swift GardenOS/Views/*.swift GardenOS/App/ContentView.swift "$OUT/home.swift" "$OUT/main.swift" 2>&1 | grep error: || true
"$OUT/dump" custom_components/garden_os/data/knowledge.json
