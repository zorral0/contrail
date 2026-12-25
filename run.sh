#!/bin/sh
# Builds Contrail and opens it as a Mac app. Extra arguments are passed to the app.
cd "$(dirname "$0")" || exit 1
swift build -c release || exit 1
A=build/Contrail.app; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Contrail" "$A/Contents/MacOS/Contrail"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Contrail</string><key>CFBundleExecutable</key><string>Contrail</string>
<key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundleIdentifier</key><string>local.contrail.app</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>Contrail looks for flights in your calendar so you don’t have to type them in. It never changes your calendar.</string>
</dict></plist>
P
# The aircraft pictures are drawn once from the models and paint in Planes. The app carries only the pictures.
R="$A/Contents/Resources"; rm -rf "$R/Planes" "$R/Tails"; mkdir -p "$R/Art"; cp Planes/liveries.json Planes/CREDITS.txt "$R/Art/"; rm -rf "$R/Data"; cp -R Data "$R/Data"
if [ ! -f "$R/Art/Logos/AC.png" ] || [ Logos -nt "$R/Art/Logos" ] || [ tools/logos.swift -nt "$R/Art/Logos" ]; then
  rm -rf "$R/Art/Logos"; swift tools/logos.swift Logos "$R/Art/Logos" || exit 1
fi
cp Logos/CREDITS.txt "$R/Art/Logos/"
if [ ! -f "$R/Art/Top-789.png" ] || [ Planes/liveries.json -nt "$R/Art/Top-789.png" ] || [ Sources/Contrail/PlaneArt.swift -nt "$R/Art/Top-789.png" ] || [ Sources/Contrail/Planes.swift -nt "$R/Art/Top-789.png" ]; then
  # Drawn by a throwaway copy and swapped in at the end, so opening Contrail meanwhile does no harm.
  echo "Drawing the aircraft… (about fifteen minutes)"; D=build/Drawing.app; rm -rf "$D" build/art; mkdir -p "$D/Contents/MacOS" build/art; cp "$A/Contents/MacOS/Contrail" "$D/Contents/MacOS/"
  sed 's/local\.contrail\.app/local.contrail.drawing/' "$A/Contents/Info.plist" > "$D/Contents/Info.plist"; codesign --force --sign - "$D" 2>/dev/null
  CONTRAIL_PLANES="$PWD/Planes" "$D/Contents/MacOS/Contrail" --bake "$PWD/build/art" || exit 1
  rm -rf "$R/Art/Side" "$R/Art/Tails" "$R/Art/Line"; cp -R build/art/. "$R/Art/"; rm -rf "$D" build/art
fi
# Draw the icon with the app's own code, then pack it in the sizes macOS wants.
I=build/AppIcon.iconset; mkdir -p "$I"
if [ ! -f "$A/Contents/Resources/AppIcon.icns" ] || [ Sources/Contrail/AppIcon.swift -nt "$A/Contents/Resources/AppIcon.icns" ] || [ Sources/Contrail/PlaneArt.swift -nt "$A/Contents/Resources/AppIcon.icns" ]; then
  codesign --force --sign - "$A" 2>/dev/null
  "$A/Contents/MacOS/Contrail" --export-icon build/icon.png || exit 1
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon.png --out "$I/icon_${s}x$s.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) build/icon.png --out "$I/icon_${s}x$s@2x.png" >/dev/null
  done
  iconutil -c icns "$I" -o "$A/Contents/Resources/AppIcon.icns" || exit 1
fi
codesign --force --sign - "$A" 2>/dev/null
[ "$1" = "--build-only" ] || open "$A" --args "$@"
