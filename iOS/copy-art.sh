#!/bin/sh
# The aircraft pictures, logos and timetable are made by run.sh for the Mac app. The phone app carries the same files.
FROM="$SRCROOT/../build/Contrail.app/Contents/Resources"; TO="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
if [ ! -d "$FROM/Art/Side" ]; then echo "error: The aircraft pictures aren't drawn yet. Run ./run.sh --build-only in the Contrail folder first."; exit 1; fi
rsync -a --delete "$FROM/Art" "$TO/" && rsync -a --delete "$SRCROOT/../Data" "$TO/"
