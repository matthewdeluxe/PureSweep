#!/bin/bash
# Recreates Resources/dmg-layout.DS_Store, the saved Finder layout build.sh puts in the disk image:
# a 640x470 window with no toolbar, 96-point icons, the background from tools/make-dmg-background.swift,
# PureSweep at (165,175), Applications at (475,175) and the "How to open" note at (320,350).
# Only needed when that layout changes; keep the numbers in step with make-dmg-background.swift.
# Run ./build.sh first (it needs dist/PureSweep.app). macOS asks once to let your terminal control Finder.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d dist/PureSweep.app ]] || { echo "Run ./build.sh first." >&2; exit 1; }
NOTE="How to open PureSweep.txt"

W="$(mktemp -d)"
trap 'hdiutil detach -quiet /Volumes/PureSweep 2>/dev/null || true; rm -rf "$W"' EXIT
mkdir -p "$W/stage/.background"
cp -R dist/PureSweep.app "$W/stage/"
ln -s /Applications "$W/stage/Applications"
cp "Resources/$NOTE" "$W/stage/"
swift tools/make-dmg-background.swift "$W/stage/.background/background.tiff" >/dev/null
hdiutil detach -quiet /Volumes/PureSweep 2>/dev/null || true      # Finder finds the window by volume name
hdiutil create -quiet -volname PureSweep -srcfolder "$W/stage" -fs HFS+ -format UDRW "$W/rw.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$W/rw.dmg"

# Finder doesn't always save the background, so check its .DS_Store and try again.
for attempt in 1 2 3 4 5; do
    osascript >/dev/null <<OSA
tell application "Finder"
    tell disk "PureSweep"
        open
        delay 1
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        try
            set pathbar visible of container window to false
        end try
        set bounds of container window to {200, 120, 840, 618}
        set opts to icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 96
        set text size of opts to 13
        set background picture of opts to file ".background:background.tiff"
        set position of item "PureSweep.app" of container window to {165, 175}
        set position of item "Applications" of container window to {475, 175}
        set position of item "$NOTE" of container window to {320, 350}
        update without registering applications
        delay 3
        close
    end tell
end tell
OSA
    sleep 3
    if LC_ALL=C grep -qa backgroundImageAlias /Volumes/PureSweep/.DS_Store &&
       [[ "$(LC_ALL=C grep -oa Iloc /Volumes/PureSweep/.DS_Store | wc -l)" -ge 3 ]]; then
        cp /Volumes/PureSweep/.DS_Store Resources/dmg-layout.DS_Store
        echo "Saved Resources/dmg-layout.DS_Store (attempt $attempt). Rebuild, then open the DMG to check it."
        exit 0
    fi
done
echo "Finder didn't save the layout after 5 attempts; Resources/dmg-layout.DS_Store is unchanged." >&2
exit 1
